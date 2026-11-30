#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([switch]$AcceptPublisherInterruption)
$ErrorActionPreference='Stop'
if (-not $AcceptPublisherInterruption) {throw 'Explicit approval of isolated UTC publisher interruption required.'}
. (Join-Path $PSScriptRoot 'desktop-utc-state.ps1')
. (Join-Path $PSScriptRoot 'desktop-utc-publisher-task.ps1')
$task=Get-DesktopUtcPublisherTask
Assert-DesktopUtcPublisherTask $task
$root=Get-DesktopUtcRoot
$target=Join-Path $root 'consumer/status.json'
$schema=Join-Path $PSScriptRoot '../desktop/contracts/utc-assurance.schema.json'
function Read-Evidence {
    if (-not (Test-Path -LiteralPath $target)) {return $null}
    try {
        $json=Get-Content -LiteralPath $target -Raw -ErrorAction Stop
        if (-not (Test-Json -Json $json -SchemaFile $schema -ErrorAction Stop)) {return $null}
        return ($json | ConvertFrom-Json -DateKind String)
    } catch {return $null}
}
function Test-Fresh($e) {
    return ($e -and $e.trusted -and $e.state -eq 'synchronised' -and $e.validUntil -and [datetimeoffset]::Parse($e.validUntil) -gt [datetimeoffset]::UtcNow)
}
function Wait-Fresh([datetimeoffset]$After,[int]$Seconds,[string]$Stage) {
    $timer=[Diagnostics.Stopwatch]::StartNew()
    do {
        $e=Read-Evidence
        $current=Get-DesktopUtcPublisherTask
        if ($current.State -eq 'Running' -and (Test-Fresh $e) -and [datetimeoffset]::Parse($e.observedAt) -gt $After) {return $e}
        Write-Host ("{0} [{1:F0}s/{2}s]: task={3}; assurance={4}; reason={5}" -f $Stage,$timer.Elapsed.TotalSeconds,$Seconds,$current.State,$e.state,$e.reason)
        Start-Sleep -Seconds 3
    } while ($timer.Elapsed.TotalSeconds -lt $Seconds)
    throw "$Stage did not establish fresh trusted publication within its acceptance window."
}
$first=Wait-Fresh ([datetimeoffset]::UtcNow) 120 'Startup'
$second=Wait-Fresh ([datetimeoffset]::Parse($first.observedAt)) 30 'Continuous publication'
Write-Host 'PASS: background task publishes and renews trusted evidence without a foreground publisher.'
try {
    Write-Host 'Disabling and stopping only the UTC publisher task; waiting for evidence expiry.'
    Disable-ScheduledTask -InputObject (Get-DesktopUtcPublisherTask) | Out-Null
    Stop-ScheduledTask -InputObject (Get-DesktopUtcPublisherTask)
    $timer=[Diagnostics.Stopwatch]::StartNew()
    do {
        $e=Read-Evidence
        if (-not (Test-Fresh $e) -and (Get-DesktopUtcPublisherTask).State -ne 'Running' -and $timer.Elapsed.TotalSeconds -ge 16) {break}
        Write-Host ("Expiry [{0:F0}s/40s]: waiting for the last observation to expire." -f $timer.Elapsed.TotalSeconds)
        Start-Sleep -Seconds 2
    } while ($timer.Elapsed.TotalSeconds -lt 40)
    if ((Get-DesktopUtcPublisherTask).State -eq 'Running' -or (Test-Fresh (Read-Evidence))) {throw 'Publisher did not stop or trusted evidence remained fresh after interruption.'}
    Write-Host 'PASS: interrupted publication cannot renew trusted evidence.'
} finally {
    Enable-ScheduledTask -InputObject (Get-DesktopUtcPublisherTask) | Out-Null
}
try {
    Write-Host 'Task enabled; testing scheduler recovery without an explicit Start-ScheduledTask.'
    $recovered=Wait-Fresh ([datetimeoffset]::UtcNow) 180 'Automatic recovery'
    Write-Host "PASS: scheduled recovery renewed trusted evidence at $($recovered.observedAt)."
} catch {
    # Leave the operational task enabled even if the automatic restart acceptance fails.
    Start-ScheduledTask -InputObject (Get-DesktopUtcPublisherTask)
    throw
}
Write-Host 'PASS: unattended UTC publisher startup, freshness expiry and automatic restart (signed-in Desktop operator).'
