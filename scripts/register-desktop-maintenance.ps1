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
# Pin the exact native PowerShell installation used by the operator.
$pwsh = [Environment]::ProcessPath
if (-not $pwsh -or [IO.Path]::GetFileName($pwsh) -ine 'pwsh.exe' -or -not (Test-Path -LiteralPath $pwsh -PathType Leaf)) {
    throw 'Run maintenance registration from a native PowerShell 7 executable.'
}
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\operations'
$path = Join-Path $dir 'maintenance.json'
$script = Join-Path $PSScriptRoot 'invoke-desktop-maintenance.ps1'
$credentialScript = Join-Path $PSScriptRoot 'invoke-desktop-credential-maintenance.ps1'

function New-DesktopMaintenanceLauncher {
    # Use the Windows inbox .NET Framework compiler; no downloads, policy
    # bypasses or Windows Script Host dependency. Fail before changing tasks.
    $compiler = Join-Path $env:SystemRoot 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
    if (-not (Test-Path -LiteralPath $compiler -PathType Leaf)) {
        throw 'Windows .NET Framework 64-bit C# compiler is required for windowless maintenance.'
    }
    $source = Join-Path $PSScriptRoot 'DesktopMaintenanceLauncher.cs'
    $hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
    $launcher = Join-Path $dir "DesktopMaintenanceLauncher-$hash.exe"
    if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) {
        $temporary = Join-Path $dir "DesktopMaintenanceLauncher-$([guid]::NewGuid()).exe"
        try {
            & $compiler /nologo /target:winexe /optimize+ "/out:$temporary" $source | Out-Host
            if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $temporary -PathType Leaf)) {
                throw 'Could not build the windowless maintenance launcher.'
            }
            Move-Item -LiteralPath $temporary -Destination $launcher -ErrorAction Stop
        } finally {
            if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
        }
    }
    return $launcher
}

function New-DesktopMaintenanceActions([string]$Launcher) {
    @{
        General = New-ScheduledTaskAction -Execute $Launcher -Argument "`"$pwsh`" `"$script`" `"$path`""
        Credential = New-ScheduledTaskAction -Execute $Launcher -Argument "`"$pwsh`" `"$credentialScript`""
    }
}

if ($UpdateLaunchOnly) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw 'Existing maintenance configuration required.' }
    $existing = @(
        Get-ScheduledTask -TaskPath '\' -TaskName $task
        Get-ScheduledTask -TaskPath '\' -TaskName $credentialTask
    )
    $expected = @(
        "-NoProfile -NonInteractive -File `"$script`" -Configuration `"$path`"",
        "-NoProfile -NonInteractive -File `"$credentialScript`""
    )
    $wrapped = @(
        "`"$pwsh`" `"$script`" `"$path`"",
        "`"$pwsh`" `"$credentialScript`""
    )
    for ($i = 0; $i -lt $existing.Count; $i++) {
        $current = @($existing[$i].Actions)
        if ($current.Count -ne 1) { throw "Unexpected actions for $($existing[$i].TaskName)." }
        $direct = [IO.Path]::GetFileName($current[0].Execute) -ieq 'pwsh.exe' -and $current[0].Arguments -ceq $expected[$i]
        $alreadyWrapped = $current[0].Execute -like (Join-Path $dir 'DesktopMaintenanceLauncher-*.exe') -and $current[0].Arguments -ceq $wrapped[$i]
        if (-not ($direct -or $alreadyWrapped)) { throw "Unexpected existing action for $($existing[$i].TaskName); review before migration." }
        if ($existing[$i].State -eq 'Running') { throw "Maintenance is running: $($existing[$i].TaskName). Retry after completion." }
    }
    $launcher = New-DesktopMaintenanceLauncher
    $actions = New-DesktopMaintenanceActions $launcher
    # Only replace actions; retain the existing principal, triggers, settings
    # and protected maintenance configuration.
    Set-ScheduledTask -TaskPath '\' -TaskName $task -Action $actions.General | Out-Null
    Set-ScheduledTask -TaskPath '\' -TaskName $credentialTask -Action $actions.Credential | Out-Null
    Write-Host 'Desktop maintenance actions updated; existing schedules and configuration retained.'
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
$launcher = New-DesktopMaintenanceLauncher
$actions = New-DesktopMaintenanceActions $launcher
$action = $actions.General
$user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
$trigger = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 15) -RepetitionDuration (New-TimeSpan -Days 3650)
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 4)
Register-ScheduledTask -TaskName $task -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Force | Out-Null
$credentialAction = $actions.Credential
$credentialTrigger=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 10) -RepetitionDuration (New-TimeSpan -Days 3650)
$credentialSettings=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
Register-ScheduledTask -TaskName $credentialTask -Action $credentialAction -Trigger $credentialTrigger -Principal $principal -Settings $credentialSettings -Force | Out-Null
Write-Host 'Local windowless maintenance registered. Runs as the logged-on operator without elevating privileges; Docker must be available.'
