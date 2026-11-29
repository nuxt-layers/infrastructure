#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9_-]{8,128}$')][string]$PrivateKeyUuid,
      [Parameter(Mandatory)][securestring]$ApiToken,
      [switch]$ConfirmManagementAuthority)
$ErrorActionPreference = 'Stop'
if (-not $ConfirmManagementAuthority) { throw 'Explicit Docker management authority required.' }
$headers = @{Authorization=('Bearer '+[Net.NetworkCredential]::new('', $ApiToken).Password);Accept='application/json'}
$base = 'http://127.0.0.1:8000/api/v1'
try {
    $servers = @(Invoke-RestMethod -Uri "$base/servers" -Headers $headers -NoProxy -TimeoutSec 15)
    $existing = @($servers | Where-Object name -eq 'nuxt-layers-desktop')
    if ($existing.Count -gt 1) { throw 'Duplicate management server; reconcile explicitly.' }
    if ($existing.Count -eq 1) {
        if ($existing[0].ip -ne 'management-host' -or $existing[0].user -ne 'root' -or [int]$existing[0].port -ne 22) { throw 'Existing management server differs from approved configuration.' }
        $uuid = $existing[0].uuid
    } else {
        $body = @{name='nuxt-layers-desktop';ip='management-host';port=22;user='root';private_key_uuid=$PrivateKeyUuid;is_build_server=$false;instant_validate=$false} | ConvertTo-Json -Compress
        $created = Invoke-RestMethod -Uri "$base/servers" -Method Post -Headers $headers -ContentType 'application/json' -Body $body -NoProxy -TimeoutSec 30
        $uuid = $created.uuid
    }
    if ($uuid -notmatch '^[a-zA-Z0-9_-]{8,128}$') { throw 'Unexpected registration response.' }
    Write-Host "Management server registration: $uuid. Verify host fingerprint and validate server in Coolify before deployment."
} finally { $headers.Clear() }
