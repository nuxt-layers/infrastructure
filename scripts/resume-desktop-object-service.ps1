#Requires -Version 7
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$dir=Join-Path $env:LOCALAPPDATA 'NuxtLayers/development'
$marker=Join-Path $dir 'object-backup-restart-pending.json'
if (-not (Test-Path -LiteralPath $marker)) { return }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
# A live snapshot holds this lock throughout its stopped-provider interval.
. (Join-Path $PSScriptRoot 'desktop-object-guard.ps1')
$shared=Enter-DesktopObjectGuard $dir
try {
    $guard=[IO.File]::Open((Join-Path $dir 's3-provision.lock'),'OpenOrCreate','ReadWrite','None')
    try {
    if (-not (Test-Path -LiteralPath $marker)) { return }
    $state=Get-Content -LiteralPath $marker -Raw | ConvertFrom-Json
    if ($state.containerId -notmatch '^[a-f0-9]{64}$') { throw 'Invalid restart intent.' }
    $c=@(docker inspect $state.containerId | Out-String | ConvertFrom-Json)[0]
    if ($c.Config.Labels.'com.docker.compose.project' -ne 'nuxt-layers-development' -or $c.Config.Labels.'com.docker.compose.service' -ne 'seaweedfs' -or $c.Config.Image -ne $state.image -or @($c.Mounts | Where-Object { $_.Destination -eq '/data' -and $_.Name -eq 'nuxt-layers-development_object_data' }).Count -ne 1) { throw 'Restart intent no longer matches the original provider; reconcile explicitly.' }
    if (-not $c.State.Running) { docker start $state.containerId | Out-Null }
    Remove-Item -LiteralPath $marker -Force
    } finally { $guard.Dispose() }
} finally { Exit-DesktopObjectGuard $shared }
