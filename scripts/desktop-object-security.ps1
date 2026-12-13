# Dot-source only: the persisted network profile must survive all provider recreations.
function Get-DesktopObjectSecurityOverlay([string]$Directory,[string]$Root) {
    $profile=Join-Path $Directory 'object-security.env'
    if (-not (Test-Path -LiteralPath $profile)) { return }
    $value=(Get-Content -LiteralPath $profile -Raw).Trim()
    if ($value -notmatch '^S3_RELAY_IMAGE=traefik:v3\.8\.2@sha256:[a-f0-9]{64}$' -or $env:S3_RELAY_IMAGE) { throw 'Invalid or overridden object relay profile.' }
    @('--env-file',$profile,'-f',(Join-Path $Root 'desktop/compose.object-security.yaml'))
}
