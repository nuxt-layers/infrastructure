. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
# Dot-source: the installed server profile determines all subsequent Compose operations.
function Get-DesktopTemporalProfile([string]$ConfigDirectory) {
    $path=Join-Path $ConfigDirectory 'temporal-current.env'
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $lines=@(Get-Content -LiteralPath $path)
    if ($lines.Count -ne 2 -or $lines[0] -notmatch '^TEMPORAL_SERVER_IMAGE=((?:temporalio/server:1\.32\.3@)?sha256:[a-f0-9]{64})$') { throw 'Unrecognised installed Temporal server profile; explicit migration required.' }
    $image=$Matches[1]
    if ($lines[1] -notmatch '^NGINX_IMAGE=((?:nginx:1\.30\.9-alpine@)?sha256:[a-f0-9]{64})$') { throw 'Unrecognised installed JWKS image.' }
    $nginx=$Matches[1]
    Assert-DesktopRuntimeImage $image 'TEMPORAL_SERVER_IMAGE' 'temporalio/server:1.32.3'
    Assert-DesktopRuntimeImage $nginx 'NGINX_IMAGE' 'nginx:1.30.9-alpine'
    return @{image=$image;nginx=$nginx;executionSchema='1.19';visibilitySchema='1.14';file=$path}
}
function Get-DesktopCurrentTemporalOverlay([string]$ConfigDirectory,[string]$Root) {
    $profile=Get-DesktopTemporalProfile $ConfigDirectory
    if ($profile) {
        if ((Test-Path Env:TEMPORAL_SERVER_IMAGE) -or (Test-Path Env:NGINX_IMAGE)) { throw 'Unset ambient TEMPORAL_SERVER_IMAGE.' }
        if (-not (Test-Path -LiteralPath (Join-Path $ConfigDirectory 'temporal-security/enabled'))) { throw 'Current server profile requires authenticated Temporal.' }
        return @('--env-file',$profile.file,'-f',(Join-Path $Root 'desktop/compose.temporal-current.yaml'))
    }
}
