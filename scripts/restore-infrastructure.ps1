#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Application','Temporal','Files','Objects')][string]$Scope,
    [ValidatePattern('^[a-z][a-z0-9-]{2,30}$')][string]$RestoreId,
    [ValidatePattern('^[0-9]{8}-[0-9]{6}F(?:_[0-9]{8}-[0-9]{6}[DI])?$')][string]$BackupSet,
    [ValidatePattern('^[a-f0-9]{8,64}$')][string]$Snapshot,
    [string]$RestoreDirectory,
    [ValidatePattern('^sha256:[0-9a-f]{64}$')][string]$ImageId,
    [string]$RecoveryRepository,
    [string]$RecoveryPasswordFile,
    [switch]$AcceptRestore
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptRestore) { throw 'Explicit isolated recovery approval required.' }
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
Assert-DesktopInfrastructureEngine
if ($Scope -in @('Application','Temporal')) {
    if (-not $RestoreId) { throw 'Unique isolated RestoreId required.' }
    $parameters=@{Scope=$Scope;RestoreId=$RestoreId}
    if ($BackupSet) { $parameters.BackupSet=$BackupSet }
    if ($ImageId) { $parameters.ImageId=$ImageId }
    if ($RecoveryRepository -or $RecoveryPasswordFile) {
        if (-not ($RecoveryRepository -and $RecoveryPasswordFile -and $BackupSet -and $ImageId)) { throw 'External recovery requires exact repository, separately held key, backup set and matching local image ID.' }
        $parameters.RecoveryRepository=$RecoveryRepository;$parameters.RecoveryPasswordFile=$RecoveryPasswordFile
    }
    & (Join-Path $PSScriptRoot 'restore-desktop-database.ps1') @parameters
    return
}
if ($RecoveryRepository -or $RecoveryPasswordFile -or $BackupSet -or $ImageId) { throw 'External exact-image recovery arguments apply only to databases.' }
$config=Get-DesktopMaintenanceConfiguration
if ($Scope -eq 'Files') {
    if (-not $config.fileBackup -or -not $RestoreDirectory -or $Snapshot) { throw 'Configured file repository and independent empty restore directory required; current file procedure restores latest tagged snapshot.' }
    $f=$config.fileBackup
    & (Join-Path $PSScriptRoot 'invoke-desktop-file-backup.ps1') -ImageLock $config.imageLock -SourceDirectory $f.sourceDirectory -RepositoryDirectory $f.repositoryDirectory -PasswordFile $f.passwordFile -Operation Restore -RestoreDirectory $RestoreDirectory
} else {
    if (-not $config.objectBackup -or -not $RestoreId) { throw 'Configured object repository and unique RestoreId required.' }
    $o=$config.objectBackup
    $parameters=@{ImageLock=$config.imageLock;RepositoryDirectory=$o.repositoryDirectory;PasswordFile=$o.passwordFile;Operation='Restore';RestoreId=$RestoreId}
    if ($Snapshot) { $parameters.Snapshot=$Snapshot }
    & (Join-Path $PSScriptRoot 'invoke-desktop-object-backup.ps1') @parameters
}
Write-Host 'Isolated recovery operation completed; owner logical verification and separately authorised cutover required. No live promotion.'
