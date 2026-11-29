#Requires -Version 7
param([Parameter(Mandatory)][string]$Configuration,[switch]$ConfirmRecoveryAccepted)
$ErrorActionPreference = 'Stop'
if (-not $ConfirmRecoveryAccepted) { throw 'Review configured exports and independently verify restoration first.' }
$configurationPath = (Resolve-Path -LiteralPath $Configuration).Path
$script = (Resolve-Path (Join-Path $PSScriptRoot 'invoke-desktop-maintenance.ps1')).Path
$pwsh = (Get-Command pwsh -CommandType Application).Source
$action = New-ScheduledTaskAction -Execute $pwsh -Argument ('-NoProfile -NonInteractive -File "'+$script+'" -Configuration "'+$configurationPath+'"')
$trigger = New-ScheduledTaskTrigger -Daily -At 03:00
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 3) -StartWhenAvailable
$principal = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName 'NuxtLayers-Desktop-Maintenance' -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
