#Requires -Version 7
[CmdletBinding()]
param([switch]$RestoreDrill,[switch]$CheckFileRepository,[switch]$CheckObjectRepository,[switch]$ReportOutstanding)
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
if (@(Get-ScheduledTask -TaskName 'NuxtLayers-Desktop-*' -ErrorAction SilentlyContinue).Count) { throw 'Legacy Windows maintenance tasks must be absent.' }
$tokenStatus=Get-Content -LiteralPath (Join-Path $dir 'operations/temporal-maintenance/status.json') -Raw | ConvertFrom-Json
if ($tokenStatus.state -ne 'observed' -or [datetimeoffset]::Parse([string]$tokenStatus.observedAt) -lt [datetimeoffset]::UtcNow.AddMinutes(-30)) { throw 'Docker-owned token maintenance failed or stale.' }
. (Join-Path $PSScriptRoot 'desktop-file-maintenance-profile.ps1')
$fileState=Get-DesktopFileMaintenanceState ($config | ConvertTo-Json -Depth 6 | ConvertFrom-Json -AsHashtable) (Join-Path $dir 'operations')
if ($fileState -notin @('backup-completed-not-restore-verified','previous-backup-not-restore-verified')) { throw 'File backup worker has no current successful evidence.' }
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
& (Join-Path $PSScriptRoot 'verify-desktop-autonomous-operations.ps1') -ObservationsOnly
$message='Full operational acceptance still requires live scheduled backup/recovery, due certificate reload, deployment restart persistence, independent custody and consumer-level protocol evidence. No full-stack PASS inferred.'
if ($ReportOutstanding) {
    [pscustomobject]@{state='pending-owner-acceptance';observedAt=[datetimeoffset]::UtcNow.ToString('o');outstanding=$message} | ConvertTo-Json
    return
}
throw $message
