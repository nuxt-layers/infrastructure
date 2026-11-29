#Requires -Version 7
[CmdletBinding()]
param([switch]$RestoreDrill,[switch]$CheckFileRepository)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
& (Join-Path $PSScriptRoot 'verify-development.ps1')
& (Join-Path $PSScriptRoot 'verify-desktop-support.ps1')
& (Join-Path $PSScriptRoot 'invoke-desktop-temporal-admin.ps1') -Namespace default -Operation Describe
& (Join-Path $PSScriptRoot 'invoke-desktop-database-backup.ps1') -Operation Check
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$runtime = Get-Content -LiteralPath (Join-Path $dir 'ontology/runtime.json') -Raw | ConvertFrom-Json
if ($runtime.imageId -notmatch '^sha256:[a-f0-9]{64}$') { throw 'Invalid ontology runtime evidence.' }
docker image inspect $runtime.imageId --format '{{.Id}}' | Out-Null
$observations = @((& (Join-Path $PSScriptRoot 'get-desktop-status.ps1')) | ConvertFrom-Json)
if (@($observations | Where-Object state -in @('missing','unavailable','degraded','unknown')).Count) { throw 'Missing or degraded Desktop containers.' }
if (-not (Test-Path (Join-Path $dir 'management/registration.json'))) { throw 'Coolify management registration is incomplete.' }
if ($CheckFileRepository) {
    $config = Get-Content -LiteralPath (Join-Path $dir 'operations/maintenance.json') -Raw | ConvertFrom-Json
    if (-not $config.fileBackup) { throw 'Restic repository is not configured.' }
    $f = $config.fileBackup
    & (Join-Path $PSScriptRoot 'invoke-desktop-file-backup.ps1') -ImageLock $config.imageLock -SourceDirectory $f.sourceDirectory -RepositoryDirectory $f.repositoryDirectory -PasswordFile $f.passwordFile -Operation Check
}
if ($RestoreDrill) {
    $id = 'drill-' + [guid]::NewGuid().ToString('N').Substring(0,8)
    & (Join-Path $PSScriptRoot 'restore-desktop-database.ps1') -Scope Application -RestoreId $id
    & (Join-Path $PSScriptRoot 'restore-desktop-database.ps1') -Scope Temporal -RestoreId $id
}
Write-Host 'Observed local infrastructure gates passed. Coolify actual deployment, cross-owner isolation, source-owner logical recovery and independent LAN acceptance remain separate.'
