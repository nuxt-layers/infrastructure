#Requires -Version 7
[CmdletBinding()]
param([switch]$AcceptWitnessInterruption)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptWitnessInterruption) {throw 'Explicit isolated witness interruption approval required.'}
$read=Join-Path $PSScriptRoot 'get-desktop-utc-status.ps1'
$name='nuxt-layers-utc-witness'
$first=& $read | ConvertFrom-Json
if (-not $first.trusted) {throw 'Establish trusted baseline before interruption.'}
if ((docker inspect --format '{{index .Config.Labels "nuxt-layers.owner"}}' $name).Trim() -ne 'utc-witness') {throw 'Refusing to interrupt unrelated container.'}
Write-Host 'Recovery: stopping only the isolated witness to verify fail-closed behaviour.'
try {
    docker stop $name | Out-Null
    $lost=& $read | ConvertFrom-Json
    if ($lost.trusted -or $lost.state -ne 'unavailable') {throw 'Witness loss did not fail closed.'}
    Write-Host 'PASS: witness interruption invalidated trusted evidence.'
} finally {
    Write-Host 'Recovery: restarting witness; awaiting fresh authenticated samples (up to 180 seconds).'
    docker start $name | Out-Null
}
$timer=[Diagnostics.Stopwatch]::StartNew()
do {
    Start-Sleep -Seconds 5
    $restored=& $read | ConvertFrom-Json
    Write-Host ("Recovery [{0:F0}s/180s]: state={1}; source={2}; trusted={3}; reason={4}" -f $timer.Elapsed.TotalSeconds,$restored.state,$restored.witnessSource,$restored.trusted,$restored.reason)
    if ($restored.trusted) {Write-Host 'PASS: live witness interruption, fail-closed evidence and recovery.';return}
} while ($timer.Elapsed.TotalSeconds -lt 180)
throw 'Witness restored but trusted quality not re-established within acceptance window.'
