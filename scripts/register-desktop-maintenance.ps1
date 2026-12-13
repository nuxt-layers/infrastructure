#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding(DefaultParameterSetName='Register')]
param([Parameter(Mandatory,ParameterSetName='Register')][string]$ImageLock,
      [Parameter(Mandatory,ParameterSetName='UpdateLaunchOnly')][switch]$UpdateLaunchOnly,
      [switch]$EnableDatabaseBackup,
      [string]$FileSourceDirectory,[string]$FileRepositoryDirectory,[string]$FilePasswordFile,
      [string]$ObjectRepositoryDirectory,[string]$ObjectPasswordFile,
      [switch]$AcceptObjectDowntime,[ValidateRange(0,23)][int]$ObjectBackupHour=3,
      [Parameter(Mandatory,ParameterSetName='Remove')][switch]$Remove)
$ErrorActionPreference = 'Stop'
$task = 'NuxtLayers-Desktop-Maintenance'
$credentialTask='NuxtLayers-Desktop-CredentialMaintenance'
if ($Remove) {
    foreach ($name in @($task,$credentialTask)) {
        if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $name -Confirm:$false }
    }
    return
}
if ($UpdateLaunchOnly) { throw 'Windows maintenance launchers are retired. Use the Docker-owned maintenance provisioning procedure.' }
$legacy=@(Get-ScheduledTask -TaskName 'NuxtLayers-Desktop-*' -ErrorAction SilentlyContinue)
if ($legacy.Count) { throw 'Retire the legacy Windows tasks using retire-desktop-installation.ps1 -TasksOnly before provisioning.' }
if (Get-ScheduledTask -TaskName 'NuxtLayers-Desktop-DatabaseBackup' -ErrorAction SilentlyContinue) { throw 'Legacy daily database backup task exists; reconcile and explicitly unregister it before registering unified maintenance.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\operations'
$null = New-Item -ItemType Directory -Force -Path $dir
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
icacls $dir /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Could not restrict maintenance configuration.' }
$lockPath=(Resolve-Path -LiteralPath $ImageLock).Path
$lock=Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json -AsHashtable
$config = @{ imageLock=$lockPath; databaseBackup=[bool]$EnableDatabaseBackup; administrationRequired=[bool]$lock.TEMPORAL_UI_IMAGE }
if ($EnableDatabaseBackup -and -not (Test-Path (Join-Path $env:LOCALAPPDATA 'NuxtLayers\development\backrest\enabled'))) { throw 'Enable database backup first.' }
if ($FileSourceDirectory -or $FileRepositoryDirectory -or $FilePasswordFile) {
    if (-not ($FileSourceDirectory -and $FileRepositoryDirectory -and $FilePasswordFile)) { throw 'Supply all three file-backup paths.' }
    $config.fileBackup = @{sourceDirectory=(Resolve-Path -LiteralPath $FileSourceDirectory).Path;repositoryDirectory=(Resolve-Path -LiteralPath $FileRepositoryDirectory).Path;passwordFile=(Resolve-Path -LiteralPath $FilePasswordFile).Path}
}
if ($ObjectRepositoryDirectory -or $ObjectPasswordFile -or $AcceptObjectDowntime) {
    if (-not ($ObjectRepositoryDirectory -and $ObjectPasswordFile -and $AcceptObjectDowntime)) { throw 'Object repository, password and downtime acknowledgement required.' }
    $config.objectBackup = @{repositoryDirectory=(Resolve-Path -LiteralPath $ObjectRepositoryDirectory).Path;passwordFile=(Resolve-Path -LiteralPath $ObjectPasswordFile).Path;hour=$ObjectBackupHour}
}
$path = Join-Path $dir 'maintenance.json'
$config | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $path -Encoding utf8
Write-Host 'Protected maintenance configuration saved. No Windows scheduled tasks registered.'
