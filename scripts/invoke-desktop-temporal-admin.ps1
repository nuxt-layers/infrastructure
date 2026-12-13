#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^(default|nl-[a-z][a-z0-9-]{1,29}[a-z0-9])$')][string]$Namespace,
      [ValidateSet('Describe','Ensure')][string]$Operation='Describe')
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
. (Join-Path $PSScriptRoot '../desktop/temporal/credentials.ps1')
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development\temporal-security'
if (-not (Test-Path (Join-Path $dir 'enabled'))) { throw 'Temporal authenticated transport is not configured.' }
$image = Get-Content -LiteralPath (Join-Path $dir 'admin-image') -Raw
Ensure-DesktopRuntimeImage $image 'TEMPORAL_ADMIN_IMAGE'
$guard = [IO.File]::Open((Join-Path $dir 'operator.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $operator = Join-Path $dir 'operator'
    Assert-DesktopTemporalCertificate (Join-Path $operator 'client.crt')
    $tokenPath = Join-Path $operator 'token.jwt'
    Write-DesktopPrivateText $tokenPath (New-DesktopTemporalToken (Join-Path $dir 'authority') 'desktop-operator' @('temporal-system:admin') 10)
    function Invoke-Admin([string]$Verb) {
        $args = @('operator','namespace',$Verb,'--namespace',$Namespace,'--address','temporal:7233','--tls-ca-path','/auth/ca.crt','--tls-cert-path','/auth/client.crt','--tls-key-path','/auth/client.key','--tls-server-name','temporal')
        if ($Verb -eq 'create') { $args += @('--retention','24h') }
        docker run --rm --pull never --network nuxt-layers-development_application --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges -e HOME=/tmp --mount "type=bind,src=$operator,dst=/auth,readonly" --entrypoint /bin/sh $image -ec 'export TEMPORAL_API_KEY="$(cat /auth/token.jwt)"; exec temporal "$@"' sh @args
    }
    try {
        if ($Operation -eq 'Describe') { Invoke-Admin 'describe' | Out-Null; return }
        $ready = $false
        for ($i=0;$i -lt 20;$i++) {
            try { Invoke-Admin 'describe' | Out-Null; $ready=$true; break } catch {
                try { Invoke-Admin 'create' | Out-Null } catch {}
                Start-Sleep -Seconds 3
            }
        }
        if (-not $ready) { throw 'Authenticated namespace readiness not verified.' }
    } finally { Remove-Item -LiteralPath $tokenPath -Force -ErrorAction SilentlyContinue }
} finally { $guard.Dispose() }
