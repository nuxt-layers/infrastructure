#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][securestring]$ApiToken,
      [Parameter(Mandatory)][ValidatePattern('^SHA256:[A-Za-z0-9+/]+$')][string]$ExpectedHostFingerprint,
      [switch]$AcceptManagementAuthority)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if (-not $AcceptManagementAuthority) { throw 'Explicit approval of Docker management authority required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\management'
$guard = [IO.File]::Open((Join-Path $dir 'registration.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $ids = @(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-management' --filter 'label=com.docker.compose.service=management-host')
    if ($ids.Count -ne 1) { throw 'Exactly one Desktop management host required.' }
    $fingerprint = (docker exec $ids[0] ssh-keygen -l -f /host-keys/ssh_host_ed25519_key.pub | Out-String).Trim()
    if (($fingerprint -split '\s+')[1] -cne $ExpectedHostFingerprint) { throw 'Management SSH host identity differs.' }
    $hostKey = (docker exec $ids[0] cat /host-keys/ssh_host_ed25519_key.pub | Out-String).Trim()
    function Api([string]$Method,[string]$Path,$Body) {
        try {
            $p = @{Method=$Method;Uri="http://127.0.0.1:8000/api/v1/$Path";Authentication='Bearer';Token=$ApiToken;AllowUnencryptedAuthentication=$true;MaximumRedirection=0;NoProxy=$true;TimeoutSec=30;ErrorAction='Stop'}
            if ($null -ne $Body) { $p.ContentType='application/json'; $p.Body=($Body | ConvertTo-Json -Depth 6 -Compress) }
            Invoke-RestMethod @p
        } catch { throw "Coolify API operation failed: $Method $Path. Inspect local control-plane state; do not blindly retry creation." }
    }
    $statePath = Join-Path $dir 'registration.json'
    $state = if (Test-Path $statePath) { Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json -AsHashtable } else { @{} }
    function Save { $state | ConvertTo-Json | Set-Content -LiteralPath $statePath -Encoding utf8 }
    if ($state.fingerprint -and $state.fingerprint -cne $ExpectedHostFingerprint) { throw 'Recorded host identity differs.' }
    $name = 'nuxt-layers-desktop-management'
    if (-not $state.keyUuid) {
        $keys = @(Api GET 'security/keys' $null)
        if (@($keys | Where-Object name -eq $name).Count) { throw 'Existing key requires explicit reconciliation.' }
        $key = Api POST 'security/keys' @{name=$name;description='Local Docker Desktop management only';private_key=(Get-Content -LiteralPath (Join-Path $dir 'management') -Raw)}
        if ($key.uuid -notmatch '^[a-zA-Z0-9-]+$') { throw 'Unexpected private key creation response.' }
        $state.keyUuid = $key.uuid
        $state.fingerprint = $ExpectedHostFingerprint
        Save
    }
    if (-not $state.serverUuid) {
        $servers = @(Api GET 'servers' $null)
        if (@($servers | Where-Object { $_.name -eq $name -or $_.ip -eq 'management-host' }).Count) { throw 'Existing server requires explicit reconciliation.' }
        $server = Api POST 'servers' @{name=$name;ip='management-host';port=22;user='root';private_key_uuid=$state.keyUuid;proxy_type='none';instant_validate=$false;ssh_host_key=$hostKey}
        if ($server.uuid -notmatch '^[a-zA-Z0-9-]+$') { throw 'Unexpected server creation response.' }
        $state.serverUuid = $server.uuid
        Save
    }
    $registered = Api GET "servers/$($state.serverUuid)" $null
    if ($registered.ip -ne 'management-host' -or "$($registered.port)" -ne '22' -or $registered.user -ne 'root') { throw 'Registered server differs from the approved management endpoint.' }
    $null = Api POST "servers/$($state.serverUuid)/validate" @{install=$false}
    $state.lastValidationRequestedAt = [datetime]::UtcNow.ToString('o')
    Save
    Write-Host 'Coolify management host registered; non-installing validation requested. Confirm applied validation and disabled proxy in the local UI.'
} finally { $guard.Dispose() }
