#Requires -Version 7
using namespace System.Security.Cryptography
using namespace System.Security.Cryptography.X509Certificates
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
. (Join-Path $PSScriptRoot '../desktop/temporal/credentials.ps1')
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
Assert-DesktopRuntimeImage $lock.TEMPORAL_ADMIN_IMAGE 'TEMPORAL_ADMIN_IMAGE'
$development = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
if (-not (Test-Path (Join-Path $development 'development.env'))) { throw 'Provision protected development configuration first.' }
. (Join-Path $PSScriptRoot 'desktop-backup-repositories.ps1')
Assert-NoLegacyDesktopProfile $development
$dir = Join-Path $development 'temporal-security'
$guard = [IO.File]::Open((Join-Path $development 'temporal-security.lock'),'OpenOrCreate','ReadWrite','None')
try {
    if (-not (Test-Path $dir)) {
        $null = New-Item -ItemType Directory -Path $dir
        $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        icacls $dir /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
        New-DesktopTemporalAuthority $dir
        Write-DesktopPrivateText (Join-Path $dir 'admin-image') $lock.TEMPORAL_ADMIN_IMAGE
    }
    foreach ($file in @('authority/ca.crt','authority/ca.key','authority/jwt.key','authority/jwt.crt','public/jwks.json','server/ca.crt','server/internode.crt','server/internode.key','server/frontend.crt','server/frontend.key','operator/ca.crt','operator/client.crt','operator/client.key','admin-image')) {
        if (-not (Test-Path -LiteralPath (Join-Path $dir $file) -PathType Leaf)) { throw 'Incomplete Temporal security state; reconcile without regenerating keys.' }
    }
    foreach ($file in @('authority/ca.crt','server/internode.crt','server/frontend.crt','operator/client.crt')) { Assert-DesktopTemporalCertificate (Join-Path $dir $file) }
    if ((Get-Content -LiteralPath (Join-Path $dir 'admin-image') -Raw) -ne $lock.TEMPORAL_ADMIN_IMAGE) { throw 'Reviewed CLI image differs from persisted configuration.' }
    if ($lock.TEMPORAL_UI_IMAGE) {
        Assert-DesktopRuntimeImage $lock.TEMPORAL_UI_IMAGE 'TEMPORAL_UI_IMAGE'
        $client=Join-Path $dir 'ui-client'
        $gateway=Join-Path $dir 'ui-gateway'
        if (-not (Test-Path -LiteralPath $client) -and -not (Test-Path -LiteralPath $gateway)) {
            $null=New-Item -ItemType Directory -Path $client,$gateway
            Copy-Item -LiteralPath (Join-Path $dir 'authority/ca.crt') -Destination (Join-Path $client 'ca.crt')
            New-DesktopTemporalLeaf (Join-Path $dir 'authority') 'desktop-ui-reader' $client 'client' $false $true
            Write-DesktopTemporalUiRoute (Join-Path $dir 'authority') $gateway
        }
        foreach ($file in @('ui-client/ca.crt','ui-client/client.crt','ui-client/client.key','ui-gateway/route.yaml')) {
            if (-not (Test-Path -LiteralPath (Join-Path $dir $file) -PathType Leaf)) { throw 'Incomplete Temporal UI credential state.' }
        }
        Assert-DesktopTemporalCertificate (Join-Path $client 'client.crt')
    }
    Write-DesktopPrivateText (Join-Path $dir 'enabled') 'desktop-h2-v1'
} finally { $guard.Dispose() }
