#Requires -Version 7
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)][switch]$ConfirmRecoveryAccepted)
$ErrorActionPreference = 'Stop'
if (-not $ConfirmRecoveryAccepted) { throw 'Independent restoration acceptance required before scheduling.' }
$script = (Resolve-Path (Join-Path $PSScriptRoot 'invoke-desktop-database-backup.ps1')).Path
$pwsh = (Get-Command pwsh -CommandType Application).Source
$action = New-ScheduledTaskAction -Execute $pwsh -Argument ('-NoProfile -NonInteractive -File "'+$script+'" -Scope Both -Operation Full')
$trigger = New-ScheduledTaskTrigger -Daily -At 02:00
$settings = New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 3) -StartWhenAvailable
$principal = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
if ($PSCmdlet.ShouldProcess('NuxtLayers-Desktop-DatabaseBackup','Register daily backup task')) {
    Register-ScheduledTask -TaskName 'NuxtLayers-Desktop-DatabaseBackup' -Action $action -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
}
