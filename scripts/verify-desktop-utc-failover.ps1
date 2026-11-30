#Requires -Version 7
[CmdletBinding()]
param([switch]$AcceptWitnessInterruption)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptWitnessInterruption) {throw 'Explicit isolated witness interruption approval required.'}
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') {throw 'Docker Desktop Linux engine required.'}
$name='nuxt-layers-utc-witness'
$read=Join-Path $PSScriptRoot 'get-desktop-utc-status.ps1'
$first=& $read | ConvertFrom-Json
if (-not $first.trusted) {throw 'Establish trusted baseline before failover.'}
$rows=@(docker exec $name chronyc -c -n sources | Where-Object {$_ -match '^\^,\*,'})
if ($rows.Count -ne 1) {throw 'No unique selected peer.'}
$ip=$rows[0].Split(',')[2]
if ($ip -notmatch '^[0-9a-fA-F:.]+$') {throw 'Invalid selected peer address.'}
if ((docker exec $name chronyc sourcename $ip | Out-String).Trim() -cne $first.witnessSource) {throw 'Selected peer changed; repeat observation.'}
Write-Host "Failover: taking selected source $($first.witnessSource) offline; awaiting alternate authenticated source (up to 180 seconds)."
try {
    docker exec $name chronyc offline $ip | Out-Host
    docker exec $name chronyc reselect | Out-Host
    $timer=[Diagnostics.Stopwatch]::StartNew()
    do {
        Start-Sleep -Seconds 5
        $next=& $read | ConvertFrom-Json
        Write-Host ("Failover [{0:F0}s/180s]: state={1}; source={2}; trusted={3}; reason={4}" -f $timer.Elapsed.TotalSeconds,$next.state,$next.witnessSource,$next.trusted,$next.reason)
        if ($next.trusted -and $next.witnessSource -cne $first.witnessSource) {
            Write-Host "PASS: live authenticated witness failover from $($first.witnessSource) to $($next.witnessSource)."
            return
        }
    } while ($timer.Elapsed.TotalSeconds -lt 180)
    throw 'Alternate authenticated peer was not verified within acceptance window.'
} finally {
    Write-Host 'Failover cleanup: returning witness peers online.'
    docker exec $name chronyc online | Out-Host
}
