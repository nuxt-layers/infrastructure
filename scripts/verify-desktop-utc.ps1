#Requires -Version 7
[CmdletBinding()]
param([switch]$Offline,[ValidateRange(0,900)][int]$WaitSeconds=0)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'utc-quality.ps1')
. (Join-Path $PSScriptRoot 'desktop-utc-image.ps1')
$a='sha256:'+('a'*64)
$b='sha256:'+('b'*64)
$c='sha256:'+('c'*64)
$d='sha256:'+('d'*64)
if (-not (Test-DesktopUtcImageIdentity $a $a '')) {throw 'Exact image identity rejected'}
if (-not (Test-DesktopUtcImageIdentity $a $b $a)) {throw 'Exact manifest identity rejected'}
if (Test-DesktopUtcImageIdentity $a $b $d) {throw 'Unapproved manifest accepted'}
if (Test-DesktopUtcImageIdentity $a $b '') {throw 'Missing manifest accepted'}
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
$reader=Join-Path $PSScriptRoot 'get-desktop-utc-status.ps1'
function Test-CurrentUtcEvidence($Status) {
    return ($Status.trusted -and $Status.state -eq 'synchronised' -and $Status.validUntil -and [datetimeoffset]::Parse($Status.validUntil) -gt [datetimeoffset]::UtcNow)
}
if ($WaitSeconds -eq 0) {
    $status=& $reader | ConvertFrom-Json
} else {
    # Isolate each observation in a child process, so a stalled native command cannot extend the deadline indefinitely.
    $timer=[Diagnostics.Stopwatch]::StartNew()
    $status=$null
    Write-Host "UTC readiness: waiting for native and authenticated witness convergence (maximum $WaitSeconds seconds)."
    do {
        $remaining=$WaitSeconds-$timer.Elapsed.TotalSeconds
        if ($remaining -le 0) {break}
        $info=[Diagnostics.ProcessStartInfo]::new()
        $info.FileName=Join-Path $PSHOME 'pwsh.exe'
        foreach ($arg in @('-NoLogo','-NoProfile','-NonInteractive','-File',$reader)) {$info.ArgumentList.Add($arg)}
        $info.UseShellExecute=$false
        $info.RedirectStandardOutput=$true
        $info.RedirectStandardError=$true
        $process=[Diagnostics.Process]::Start($info)
        try {
            $stdout=$process.StandardOutput.ReadToEndAsync()
            $stderr=$process.StandardError.ReadToEndAsync()
            $budget=[int][math]::Max(1,[math]::Min(12000,($WaitSeconds-$timer.Elapsed.TotalSeconds)*1000))
            if (-not $process.WaitForExit($budget)) {
                $process.Kill($true)
                $status=$null
                Write-Host ("UTC [{0:F0}s/{1}s]: observation timed out; no trust granted." -f $timer.Elapsed.TotalSeconds,$WaitSeconds)
            } elseif ($process.ExitCode -eq 0 -and $stdout.IsCompletedSuccessfully) {
                $status=$stdout.Result | ConvertFrom-Json
                if (Test-CurrentUtcEvidence $status) {break}
                Write-Host ("UTC [{0:F0}s/{1}s]: {2}; {3}; native={4}; witness={5}; skew={6} ppm" -f $timer.Elapsed.TotalSeconds,$WaitSeconds,$status.state,$status.reason,$status.appliedSource,$status.witnessSource,$status.skewPpm)
            } else {
                $status=$null
                Write-Host ("UTC [{0:F0}s/{1}s]: observation failed; no trust granted." -f $timer.Elapsed.TotalSeconds,$WaitSeconds)
            }
        } finally {
            if (-not $process.HasExited) {$process.Kill($true)}
            $process.Dispose()
        }
        $remaining=$WaitSeconds-$timer.Elapsed.TotalSeconds
        if ($remaining -gt 0) {Start-Sleep -Milliseconds ([int][math]::Min(5000,$remaining*1000))}
    } while ($timer.Elapsed.TotalSeconds -lt $WaitSeconds)
}
if ($status) {$status | ConvertTo-Json -Depth 5 | Write-Host}
if (-not $status -or -not (Test-CurrentUtcEvidence $status)) {throw 'Live host UTC assurance not established. Do not reprovision or treat stale evidence as trusted.'}
Write-Host 'PASS: current native host and authenticated UTC witness evidence.'
