#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,
      [switch]$EnableDatabaseBackup,
      [string]$FileSourceDirectory,[string]$FileRepositoryDirectory,[string]$FilePasswordFile,
      [string]$ObjectRepositoryDirectory,[string]$ObjectPasswordFile,
      [switch]$AcceptObjectDowntime,[ValidateRange(0,23)][int]$ObjectBackupHour=3,
      [switch]$Remove)
$ErrorActionPreference = 'Stop'
$task = 'NuxtLayers-Desktop-Maintenance'
$credentialTask='NuxtLayers-Desktop-CredentialMaintenance'
if ($Remove) {
    foreach ($name in @($task,$credentialTask)) {
        if (Get-ScheduledTask -TaskName $name -ErrorAction SilentlyContinue) { Unregister-ScheduledTask -TaskName $name -Confirm:$false }
    }
    return
}
if (Get-ScheduledTask -TaskName 'NuxtLayers-Desktop-DatabaseBackup' -ErrorAction SilentlyContinue) { throw 'Legacy daily database backup task exists; reconcile and explicitly unregister it before registering unified maintenance.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\operations'
$null = New-Item -ItemType Directory -Force -Path $dir
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
icacls $dir /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'Could not restrict maintenance configuration.' }
$config = @{ imageLock=(Resolve-Path -LiteralPath $ImageLock).Path; databaseBackup=[bool]$EnableDatabaseBackup }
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
$script = Join-Path $PSScriptRoot 'invoke-desktop-maintenance.ps1'
# Pin both tasks to the executable of the current PowerShell 7 process.
# Get-Command can return multiple installations (PATH aliases and shims).
$pwsh = [Environment]::ProcessPath
if (-not $pwsh -or [IO.Path]::GetFileName($pwsh) -ine 'pwsh.exe' -or -not (Test-Path -LiteralPath $pwsh -PathType Leaf)) {
    throw 'Run maintenance registration from a native PowerShell 7 executable.'
}
$action = New-ScheduledTaskAction -Execute $pwsh -Argument "-NoProfile -NonInteractive -File `"$script`" -Configuration `"$path`""
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 15) -RepetitionDuration (New-TimeSpan -Days 3650)
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 4)
Register-ScheduledTask -TaskName $task -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
$credentialScript=Join-Path $PSScriptRoot 'invoke-desktop-credential-maintenance.ps1'
$credentialAction=New-ScheduledTaskAction -Execute $pwsh -Argument "-NoProfile -NonInteractive -File `"$credentialScript`""
$credentialTrigger=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 10) -RepetitionDuration (New-TimeSpan -Days 3650)
$credentialSettings=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
Register-ScheduledTask -TaskName $credentialTask -Action $credentialAction -Trigger $credentialTrigger -Principal $principal -Settings $credentialSettings -Force | Out-Null
Write-Host 'Local maintenance registered. Runs as the logged-on operator without elevating privileges; Docker must be available.'
