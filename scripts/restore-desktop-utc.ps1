#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([switch]$AcceptHostTimeChange)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptHostTimeChange) {throw 'Explicit approval required to restore host time policy.'}
. (Join-Path $PSScriptRoot 'desktop-utc-state.ps1')
. (Join-Path $PSScriptRoot 'desktop-utc-publisher-task.ps1')
$root=Get-DesktopUtcRoot
$state=Join-Path $root 'private'
Assert-DesktopUtcDirectory $root
Assert-DesktopUtcDirectory $state
Assert-DesktopUtcDirectory (Join-Path $root 'consumer')
if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain -or (Test-Path 'HKLM:\SOFTWARE\Policies\Microsoft\W32Time')) {throw 'Domain or group policy now governs time; operator reconciliation required.'}
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') {throw 'Docker Desktop Linux engine required.'}
$rollback=Join-Path $state 'rollback.json'
$b=Get-Content -LiteralPath $rollback -Raw | ConvertFrom-Json
if ($b.service.StartMode -notin @('Auto','Manual','Disabled') -or $b.service.State -notin @('Running','Stopped')) {throw 'Unrecognised original service state.'}
$name='nuxt-layers-utc-witness'
$ids=@(docker ps -a --filter "name=^/${name}$" --format '{{.ID}}')
if ($ids.Count -gt 1 -or ($ids.Count -eq 1 -and (docker inspect --format '{{index .Config.Labels "nuxt-layers.owner"}}' $ids[0]).Trim() -ne 'utc-witness')) {throw 'Unrelated witness container; refuse removal.'}
# Retire the owned automatic task before invalidating evidence. Manual publishers must be stopped.
Remove-DesktopUtcPublisherTask
$deadline=[Diagnostics.Stopwatch]::StartNew()
$lock=$null
do {
    try {$lock=[IO.File]::Open((Join-Path $state 'publisher.lock'),'OpenOrCreate','ReadWrite','None')}
    catch [IO.IOException] {Start-Sleep -Milliseconds 250}
} until ($lock -or $deadline.Elapsed.TotalSeconds -ge 15)
if (-not $lock) {throw 'Publisher still active. Stop manual publication before restoring native policy.'}
try {
# Invalidate evidence before restoring native time.
Remove-Item -LiteralPath (Join-Path $state 'applied.json') -ErrorAction SilentlyContinue
Remove-Item -LiteralPath (Join-Path $root 'consumer/status.json') -ErrorAction SilentlyContinue
if ($ids.Count -eq 1) {docker rm -f $ids[0] | Out-Null}
$parameters='HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters'
$config='HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Config'
$serviceKey='HKLM:\SYSTEM\CurrentControlSet\Services\W32Time'
function Restore-Value($Path,$Name,$Value) {
    if ($null -eq $Value) {Remove-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction SilentlyContinue}
    else {Set-ItemProperty -LiteralPath $Path -Name $Name -Value $Value}
}
Set-Service W32Time -StartupType Manual
Start-Service W32Time
foreach ($k in @('Type','NtpServer')) {Restore-Value $parameters $k $b.parameters.$k}
foreach ($k in @('MinPollInterval','MaxPollInterval')) {Restore-Value $config $k $b.config.$k}
w32tm /config /update | Out-Host
if ($b.service.State -eq 'Stopped') {Stop-Service W32Time}
$startup=switch ($b.service.StartMode) {'Auto' {'Automatic'} 'Manual' {'Manual'} 'Disabled' {'Disabled'}}
Set-Service W32Time -StartupType $startup
Restore-Value $serviceKey 'DelayedAutoStart' $b.delayedAutoStart
foreach ($k in @('Type','NtpServer')) {if ((Get-ItemProperty -LiteralPath $parameters -Name $k -ErrorAction SilentlyContinue).$k -ne $b.parameters.$k) {throw "Restore mismatch: $k"}}
foreach ($k in @('MinPollInterval','MaxPollInterval')) {if ((Get-ItemProperty -LiteralPath $config -Name $k -ErrorAction SilentlyContinue).$k -ne $b.config.$k) {throw "Restore mismatch: $k"}}
$actual=Get-CimInstance Win32_Service -Filter "Name='W32Time'"
if ($actual.StartMode -ne $b.service.StartMode -or $actual.State -ne $b.service.State) {throw 'Restored Windows service state differs.'}
Move-Item -LiteralPath $rollback -Destination (Join-Path $state ('restored-'+[guid]::NewGuid().ToString()+'.json'))
Write-Host 'PASS: original Windows Time settings and service state restored; UTC assurance invalidated. Original clock synchronisation is not independently verified.'
} finally {$lock.Dispose()}
