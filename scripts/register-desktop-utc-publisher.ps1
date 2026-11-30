#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([switch]$AcceptHostPublisher)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptHostPublisher) {throw 'Explicit approval of the host-side elevated publisher task is required.'}
. (Join-Path $PSScriptRoot 'desktop-utc-state.ps1')
. (Join-Path $PSScriptRoot 'desktop-utc-publisher-task.ps1')
$root=Get-DesktopUtcRoot
$private=Join-Path $root 'private'
Assert-DesktopUtcDirectory $root
Assert-DesktopUtcDirectory $private
Assert-DesktopUtcDirectory (Join-Path $root 'consumer')
$record=Get-Content (Join-Path $private 'applied.json') -Raw | ConvertFrom-Json
$policyPath=Join-Path $PSScriptRoot '../desktop/time/policy.json'
if ($record.policyHash -cne (Get-FileHash -LiteralPath $policyPath).Hash) {throw 'Applied policy differs from reviewed runtime.'}
. (Join-Path $PSScriptRoot 'desktop-utc-executables.ps1')
$pwsh=Assert-DesktopUtcExecutable (Join-Path $PSHOME 'pwsh.exe') 'pwsh.exe'
$docker=Assert-DesktopUtcExecutable (Get-Command docker.exe -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source 'docker.exe'
Write-Host "Protected PowerShell: $pwsh"
Write-Host "Protected Docker CLI: $docker"
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (& $docker context show).Trim() -ne 'desktop-linux' -or (& $docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') {throw 'Docker Desktop Linux engine required for registration.'}
$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$task=Get-DesktopUtcPublisherTask
if ($task) {Remove-DesktopUtcPublisherTask}
$runtime=Join-Path $private 'publisher'
Initialize-DesktopUtcDirectory $runtime ''
foreach ($rel in @('scripts','desktop','desktop/time','desktop/contracts','docker-config')) {
    Initialize-DesktopUtcDirectory (Join-Path $runtime $rel) ''
}
$files=@('scripts/run-desktop-utc-publisher.ps1','scripts/publish-desktop-utc-status.ps1','scripts/get-desktop-utc-status.ps1','scripts/desktop-utc-state.ps1','scripts/desktop-utc-executables.ps1','scripts/desktop-utc-image.ps1','scripts/utc-quality.ps1','desktop/time/policy.json','desktop/contracts/utc-assurance.schema.json')
$repo=Split-Path $PSScriptRoot -Parent
$admin=[Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
foreach ($rel in $files) {
    $source=Join-Path $repo $rel
    $destination=Join-Path $runtime $rel
    if (Test-Path -LiteralPath $destination) {
        if ((Get-Item -LiteralPath $destination -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Unsafe publisher runtime file'}
        Remove-Item -LiteralPath $destination -Force
    }
    [IO.File]::WriteAllBytes($destination,[IO.File]::ReadAllBytes($source))
    $acl=Get-Acl -LiteralPath $destination
    $acl.SetOwner($admin)
    Set-Acl -LiteralPath $destination -AclObject $acl
    if ((Get-FileHash -LiteralPath $destination).Hash -cne (Get-FileHash -LiteralPath $source).Hash) {throw 'Publisher runtime copy differs'}
}
# Private Docker configuration: no dependency on the operator's writable context store.
$dockerConfig=Join-Path $runtime 'docker-config'
if (@(& $docker --config $dockerConfig context ls --format '{{.Name}}') -contains 'desktop-linux') {
    & $docker --config $dockerConfig context update desktop-linux --docker 'host=npipe:////./pipe/dockerDesktopLinuxEngine' | Out-Null
} else {
    & $docker --config $dockerConfig context create desktop-linux --docker 'host=npipe:////./pipe/dockerDesktopLinuxEngine' | Out-Null
}
& $docker --config $dockerConfig context use desktop-linux | Out-Null
if ((& $docker --config $dockerConfig info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') {throw 'Private context cannot reach Docker Desktop.'}
# Ensure context files are administrator-owned as well as protected by their parent.
foreach ($item in Get-ChildItem -LiteralPath $dockerConfig -Recurse -Force) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Unsafe Docker context path'}
    $acl=Get-Acl -LiteralPath $item.FullName
    $acl.SetOwner($admin)
    Set-Acl -LiteralPath $item.FullName -AclObject $acl
}
$executables=Join-Path $runtime 'executables.json'
if (Test-Path -LiteralPath $executables) {
    if ((Get-Item -LiteralPath $executables -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Unsafe executable configuration'}
    Remove-Item -LiteralPath $executables -Force
}
[IO.File]::WriteAllText($executables,(@{pwsh=$pwsh;docker=$docker}|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
$acl=Get-Acl -LiteralPath $executables
$acl.SetOwner($admin)
Set-Acl -LiteralPath $executables -AclObject $acl
$entry=Join-Path $runtime 'scripts/run-desktop-utc-publisher.ps1'
$action=New-ScheduledTaskAction -Execute $pwsh -Argument ('-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -File "'+$entry+'"') -WorkingDirectory $runtime
$repeat=New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1)
if (-not $repeat.Repetition -or $repeat.Repetition.Interval -ne 'PT1M') {throw 'Scheduler did not create the required minute repetition pattern.'}
$repeat.Repetition.StopAtDurationEnd=$false
# No Duration: repeat indefinitely; IgnoreNew prevents duplicate instances.
$triggers=@((New-ScheduledTaskTrigger -AtLogOn -User $identity.Name),$repeat)
$principal=New-ScheduledTaskPrincipal -UserId $identity.User.Value -LogonType Interactive -RunLevel Highest
$settings=New-ScheduledTaskSettingsSet -MultipleInstances IgnoreNew -ExecutionTimeLimit ([TimeSpan]::Zero) -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskPath '\' -TaskName 'NuxtLayers-UTC-Publisher' -Description 'NuxtLayers infrastructure-owned UTC evidence publisher v1' -Action $action -Trigger $triggers -Principal $principal -Settings $settings | Out-Null
try {
    $scheduler=New-Object -ComObject 'Schedule.Service'
    $scheduler.Connect()
    $registered=$scheduler.GetFolder('\').GetTask('NuxtLayers-UTC-Publisher')
    # TASK_DONT_ADD_PRINCIPAL_ACE prevents implicit access for the interactive user.
    $registered.SetSecurityDescriptor('O:BAG:BAD:P(A;;GA;;;SY)(A;;GA;;;BA)',16)
    $security=[Security.AccessControl.RawSecurityDescriptor]::new($registered.GetSecurityDescriptor(7))
    if ($security.Owner.Value -ne 'S-1-5-32-544' -or @($security.DiscretionaryAcl | Where-Object {$_.SecurityIdentifier.Value -notin @('S-1-5-18','S-1-5-32-544')}).Count) {throw 'Task security descriptor is not administrator/SYSTEM-only.'}
} catch {
    Remove-DesktopUtcPublisherTask
    throw
}
Start-ScheduledTask -TaskPath '\' -TaskName 'NuxtLayers-UTC-Publisher'
Write-Host 'UTC publisher registered and started. It runs automatically in this operator account while signed in, including Docker Desktop restarts; no elevated terminal is required.'
