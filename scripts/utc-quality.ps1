# Pure policy evaluation. No clock mutation or provider calls.
function Get-UtcQualityState {
    param([hashtable]$Policy,[hashtable]$Evidence)
    if (-not $Evidence.policyApplied -or -not $Evidence.nativeVerified -or -not $Evidence.witnessAuthenticated -or -not $Evidence.consistent -or -not $Evidence.leapNormal) { return 'unavailable' }
    foreach ($key in @('nativeAgeSeconds','ageSeconds','offsetMilliseconds','uncertaintyMilliseconds','skewPpm')) {
        if ($null -eq $Evidence[$key] -or -not [double]::IsFinite([double]$Evidence[$key])) { return 'unavailable' }
    }
    if ($Evidence.ageSeconds -lt 0 -or $Evidence.nativeAgeSeconds -lt 0 -or $Evidence.uncertaintyMilliseconds -lt 0 -or $Evidence.skewPpm -lt 0) { return 'unavailable' }
    if ($Evidence.ageSeconds -gt $Policy.maxHoldoverSeconds -or $Evidence.nativeAgeSeconds -gt $Policy.maxNativeAgeSeconds) { return 'unavailable' }
    if ([math]::Abs($Evidence.offsetMilliseconds) -gt $Policy.maxOffsetMilliseconds -or $Evidence.uncertaintyMilliseconds -gt $Policy.maxUncertaintyMilliseconds -or $Evidence.skewPpm -gt $Policy.maxSkewPpm) { return 'degraded' }
    if ($Evidence.ageSeconds -gt $Policy.maxWitnessAgeSeconds -or -not $Evidence.reachable) { return 'holdover' }
    return 'synchronised'
}
