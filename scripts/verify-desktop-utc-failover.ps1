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
try {
    docker exec $name chronyc offline $ip | Out-Host
    docker exec $name chronyc reselect | Out-Host
    $timer=[Diagnostics.Stopwatch]::StartNew()
    do {
        Start-Sleep -Seconds 5
        $next=& $read | ConvertFrom-Json
        if ($next.trusted -and $next.witnessSource -cne $first.witnessSource) {
            Write-Host "PASS: live authenticated witness failover from $($first.witnessSource) to $($next.witnessSource)."
            return
        }
    } while ($timer.Elapsed.TotalSeconds -lt 180)
    throw 'Alternate authenticated peer was not verified within acceptance window.'
} finally {docker exec $name chronyc online | Out-Host}
