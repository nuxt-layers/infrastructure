#Requires -Version 7
[CmdletBinding()]
param([switch]$Offline)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'utc-quality.ps1')
. (Join-Path $PSScriptRoot 'desktop-utc-image.ps1')
$a='sha256:'+('a'*64)
$b='sha256:'+('b'*64)
$c='sha256:'+('c'*64)
$d='sha256:'+('d'*64)
if (-not (Test-DesktopUtcImageIdentity $a $a '')) {throw 'Exact image identity rejected'}
if (-not (Test-DesktopUtcImageIdentity $a $b $a)) {throw 'Exact manifest identity rejected'}
if (-not (Test-DesktopUtcImageIdentity $a $b $c @($c))) {throw 'Approved manifest membership rejected'}
if (Test-DesktopUtcImageIdentity $a $b $d @($c)) {throw 'Unapproved manifest accepted'}
if (Test-DesktopUtcImageIdentity $a $b '' @($c)) {throw 'Missing manifest accepted'}
if (Test-DesktopUtcImageIdentity 'latest' 'latest' '') {throw 'Mutable image tag accepted'}
Write-Host 'PASS: isolated immutable image identity cases.'
$p=Get-Content (Join-Path $PSScriptRoot '../desktop/time/policy.json') -Raw | ConvertFrom-Json -AsHashtable
$base=@{policyApplied=$true;nativeVerified=$true;witnessAuthenticated=$true;consistent=$true;leapNormal=$true;reachable=$true;nativeAgeSeconds=10;ageSeconds=10;offsetMilliseconds=12;uncertaintyMilliseconds=100;skewPpm=2}
function Check($changes,$expected) {
    $e=$base.Clone(); foreach ($k in $changes.Keys) {$e[$k]=$changes[$k]}
    if ((Get-UtcQualityState $p $e) -ne $expected) {throw "Quality state expected $expected"}
}
Check @{} synchronised
Check @{policyApplied=$false} unavailable
Check @{witnessAuthenticated=$false} unavailable
Check @{consistent=$false} unavailable
Check @{ageSeconds=-1} unavailable
Check @{ageSeconds=181} holdover
Check @{reachable=$false} holdover
Check @{ageSeconds=601} unavailable
Check @{offsetMilliseconds=1001} degraded
Check @{uncertaintyMilliseconds=2001} degraded
Check @{skewPpm=101} degraded
Check @{nativeAgeSeconds=901} unavailable
Check @{} synchronised
Write-Host 'PASS: isolated policy states (not live UTC evidence).'
if ($Offline) {return}
$status=& (Join-Path $PSScriptRoot 'get-desktop-utc-status.ps1') | ConvertFrom-Json
$status | ConvertTo-Json -Depth 5 | Write-Host
if (-not $status.trusted -or $status.state -ne 'synchronised' -or -not $status.validUntil -or [datetimeoffset]::Parse($status.validUntil) -le [datetimeoffset]::UtcNow) {throw 'Live host UTC assurance not established.'}
Write-Host 'PASS: current native host and authenticated UTC witness evidence.'
