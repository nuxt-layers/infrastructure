#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Application','Temporal','Databases','Files','Objects')][string]$Scope,
    [ValidateSet('Backup','Check','Info','Initialise')][string]$Operation='Backup',
    [ValidateSet('full','diff','incr')][string]$Type='full',
    [switch]$AcceptBackup,
    [switch]$AcceptObjectDowntime
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptBackup) { throw 'Explicit backup operation approval required.' }
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
Assert-DesktopInfrastructureEngine
$base=Get-DesktopInfrastructureRoot
if (Test-Path -LiteralPath (Join-Path $base 'development/application-upgrade-pending.json')) { throw 'Database upgrade recovery pending; reconcile first.' }
if ($Scope -in @('Application','Temporal','Databases')) {
    if ($Operation -eq 'Initialise') { throw 'Initialise database protection through the installation procedure.' }
    $dbScope=if($Scope -eq 'Databases'){'Both'}else{$Scope}
    & (Join-Path $PSScriptRoot 'invoke-desktop-database-backup.ps1') -Scope $dbScope -Operation $Operation -Type $Type
    return
}
if ($Operation -eq 'Info') { throw 'Info currently applies to database repositories; use Check for file/object integrity.' }
$config=Get-DesktopMaintenanceConfiguration
if ($Scope -eq 'Files') {
    if (-not $config.fileBackup) { throw 'File repository and consistent source export not configured.' }
    $f=$config.fileBackup
    & (Join-Path $PSScriptRoot 'invoke-desktop-file-backup.ps1') -ImageLock $config.imageLock -SourceDirectory $f.sourceDirectory -RepositoryDirectory $f.repositoryDirectory -PasswordFile $f.passwordFile -Operation $Operation
} else {
    if (-not $config.objectBackup) { throw 'Independent object repository not configured.' }
    $o=$config.objectBackup
    & (Join-Path $PSScriptRoot 'invoke-desktop-object-backup.ps1') -ImageLock $config.imageLock -RepositoryDirectory $o.repositoryDirectory -PasswordFile $o.passwordFile -Operation $Operation -AcceptObjectDowntime:$AcceptObjectDowntime
}
Write-Host 'Scoped operation completed. No cross-provider consistency or restoration claim.'
