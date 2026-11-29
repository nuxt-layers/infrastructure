#Requires -Version 7
[CmdletBinding()]
param([switch]$RestoreDrill,[switch]$CheckFileRepository,[switch]$CheckObjectRepository)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
& (Join-Path $PSScriptRoot 'verify-development.ps1')
& (Join-Path $PSScriptRoot 'verify-desktop-support.ps1')
& (Join-Path $PSScriptRoot 'invoke-desktop-temporal-admin.ps1') -Namespace default -Operation Describe
& (Join-Path $PSScriptRoot 'invoke-desktop-database-backup.ps1') -Operation Check
$dir=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$runtime=Get-Content -LiteralPath (Join-Path $dir 'ontology/runtime.json') -Raw | ConvertFrom-Json
if ($runtime.imageId -notmatch '^sha256:[a-f0-9]{64}$') { throw 'Invalid ontology runtime evidence.' }
docker image inspect $runtime.imageId --format '{{.Id}}' | Out-Null
$observations=@((& (Join-Path $PSScriptRoot 'get-desktop-status.ps1')) | ConvertFrom-Json)
if (@($observations | Where-Object state -in @('missing','unavailable','degraded','unknown')).Count) { throw 'Missing or degraded Desktop containers.' }
$registration=Get-Content -LiteralPath (Join-Path $dir 'management/registration.json') -Raw | ConvertFrom-Json
if (-not $registration.probeVerifiedAt -or -not $registration.probeUuid) { throw 'Coolify deployment probe has not been verified.' }
$probe=Invoke-RestMethod -Uri 'http://127.0.0.1:18082/' -NoProxy -MaximumRedirection 0 -TimeoutSec 5
if ("$probe".Trim() -cne 'nuxt-layers-desktop-bind-probe-v1') { throw 'Coolify deployed probe unavailable or incorrect.' }
$certificates=@((& (Join-Path $PSScriptRoot 'get-desktop-credential-health.ps1')) | ConvertFrom-Json)
if (@($certificates | Where-Object state -ne 'current').Count) { throw 'Temporal credential renewal required.' }
$config=Get-Content -LiteralPath (Join-Path $dir 'operations/maintenance.json') -Raw | ConvertFrom-Json
if (-not $config.databaseBackup -or -not $config.fileBackup -or -not $config.objectBackup) { throw 'All three recovery schedules must be configured before full Desktop operational acceptance.' }
foreach ($task in @('NuxtLayers-Desktop-Maintenance','NuxtLayers-Desktop-CredentialMaintenance')) {
    $entry=Get-ScheduledTask -TaskName $task
    if ($entry.State -eq 'Disabled') { throw "Required maintenance task disabled: $task" }
}
$f=$config.fileBackup
$o=$config.objectBackup
if ($CheckFileRepository) {
    & (Join-Path $PSScriptRoot 'invoke-desktop-file-backup.ps1') -ImageLock $config.imageLock -SourceDirectory $f.sourceDirectory -RepositoryDirectory $f.repositoryDirectory -PasswordFile $f.passwordFile -Operation Check
}
if ($CheckObjectRepository) {
    & (Join-Path $PSScriptRoot 'invoke-desktop-object-backup.ps1') -ImageLock $config.imageLock -RepositoryDirectory $o.repositoryDirectory -PasswordFile $o.passwordFile -Operation Check
}
if ($RestoreDrill) {
    $id='drill-'+[guid]::NewGuid().ToString('N').Substring(0,8)
    & (Join-Path $PSScriptRoot 'restore-desktop-database.ps1') -Scope Application -RestoreId $id
    & (Join-Path $PSScriptRoot 'restore-desktop-database.ps1') -Scope Temporal -RestoreId $id
    & (Join-Path $PSScriptRoot 'invoke-desktop-object-backup.ps1') -ImageLock $config.imageLock -RepositoryDirectory $o.repositoryDirectory -PasswordFile $o.passwordFile -Operation Restore -RestoreId $id
}
Write-Host 'Observed infrastructure gates passed. Cross-owner protocol checks, source-owner logical recovery and independent LAN/restart acceptance remain separate.'
