#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'utc-quality.ps1')
. (Join-Path $PSScriptRoot 'desktop-utc-state.ps1')
$policyPath=Join-Path $PSScriptRoot '../desktop/time/policy.json'
$p=Get-Content -LiteralPath $policyPath -Raw | ConvertFrom-Json -AsHashtable
$e=[ordered]@{
    schemaVersion=1; environment='docker-desktop-development'; hostIdentity=[Environment]::MachineName
    desiredPolicyRevision=$p.revision; appliedPolicyRevision=$null; requestedSources=@($p.windowsPeers); requestedWitnessSources=@($p.ntsPeers)
    appliedSource=$null; witnessSource=$null; nativeAuthentication='unverified'; witnessAuthentication='unverified'
    state='unavailable'; reason='missing-evidence'; observedAt=$null; validUntil=$null; lastTrustedSynchronisation=$null
    nativeAgeSeconds=$null; ageSeconds=$null; offsetMilliseconds=$null; containerOffsetMilliseconds=$null
    uncertaintyMilliseconds=$null; driftPpm=$null; skewPpm=$null; leapPolicy=$p.leapPolicy; trusted=$false
}
$q=@{policyApplied=$false;nativeVerified=$false;witnessAuthenticated=$false;consistent=$false;leapNormal=$false;reachable=$false}
$inv=[Globalization.CultureInfo]::InvariantCulture
$startedAt=[datetimeoffset]::UtcNow
$observationTimer=[Diagnostics.Stopwatch]::StartNew()
function Number([string]$s) { $v=[double]::Parse($s,$inv); if (-not [double]::IsFinite($v)) {throw 'Nonfinite observation'}; return $v }
function Read-Docker([string[]]$ArgsList) {
    $result=@(docker exec nuxt-layers-utc-witness @ArgsList)
    if ($LASTEXITCODE -ne 0) {throw 'Witness command failed'}
    return ($result -join "`n").Trim()
}
try {
    if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') {throw 'Wrong engine'}
    $root=Get-DesktopUtcRoot
    Assert-DesktopUtcDirectory $root
    Assert-DesktopUtcDirectory (Join-Path $root 'private')
    $record=Get-Content -LiteralPath (Join-Path $root 'private/applied.json') -Raw | ConvertFrom-Json
    $containers=(docker inspect nuxt-layers-utc-witness | Out-String) | ConvertFrom-Json -NoEnumerate
    if ($containers.Count -ne 1) {throw 'Expected exactly one witness container'}
    $inspect=$containers[0]
    $checks=[ordered]@{
        revision=($record.revision -ceq $p.revision)
        policyHash=($record.policyHash -ceq (Get-FileHash -LiteralPath $policyPath -Algorithm SHA256).Hash)
        imageIdentity=($record.imageId -ceq $inspect.Image)
        ownerLabel=($inspect.Config.Labels.'nuxt-layers.owner' -ceq 'utc-witness')
        policyLabel=($inspect.Config.Labels.'nuxt-layers.policy' -ceq $p.revision)
        running=($inspect.State.Running -eq $true)
        unprivileged=($inspect.HostConfig.Privileged -eq $false)
        readOnlyRoot=($inspect.HostConfig.ReadonlyRootfs -eq $true)
        droppedCapabilities=('ALL' -in $inspect.HostConfig.CapDrop -or 'CAP_ALL' -in $inspect.HostConfig.CapDrop)
        noAddedCapabilities=(@($inspect.HostConfig.CapAdd | Where-Object {$_}).Count -eq 0)
        noPublishedPorts=(@($inspect.HostConfig.PortBindings.PSObject.Properties | Where-Object {$_}).Count -eq 0)
        noExternalMounts=(@($inspect.Mounts | Where-Object {$_.Type -ne 'tmpfs'}).Count -eq 0)
    }
    $failed=@($checks.GetEnumerator() | Where-Object {-not $_.Value} | ForEach-Object {$_.Key})
    if ($failed.Count) {throw ('Applied policy mismatch: '+($failed -join ', '))}
    $q.policyApplied=$true
    $e.appliedPolicyRevision=$record.revision
    $e.appliedSource=(w32tm /query /source | Out-String).Trim() -replace ',0x[0-9a-fA-F]+$',''
    $native=(w32tm /query /status /verbose | Out-String)
    $reg=Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters'
    $nativeConfig=Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Config'
    $configured=@($reg.NtpServer -split '\s+' | Where-Object {$_} | ForEach-Object {$_ -replace ',0x[0-9a-fA-F]+$',''} | Sort-Object)
    $expected=@($p.windowsPeers | Sort-Object)
    $age=[regex]::Match($native,'(?im)^Time since Last Good Sync Time:\s*([0-9.]+)s\s*$')
    $nativeLeap=[regex]::Match($native,'(?im)^Leap Indicator:\s*0\b')
    $nativeError=[regex]::Match($native,'(?im)^Last Sync Error:\s*0\b')
    $nativeState=[regex]::Match($native,'(?im)^State Machine:\s*2\b')
    if ($age.Success) {$e.nativeAgeSeconds=Number $age.Groups[1].Value}
    $q.nativeVerified=(-not (Test-Path 'HKLM:\SOFTWARE\Policies\Microsoft\W32Time') -and $reg.Type -eq 'NTP' -and $nativeConfig.MinPollInterval -eq 6 -and $nativeConfig.MaxPollInterval -eq 8 -and ($configured -join ',') -ceq ($expected -join ',') -and $e.appliedSource -in $p.windowsPeers -and (Get-Service W32Time).Status -eq 'Running' -and $age.Success -and $nativeLeap.Success -and $nativeError.Success -and $nativeState.Success)
    if (-not $q.nativeVerified) {
        Write-Verbose ('Native synchronisation not verified: '+(($native -split '\r?\n' | Where-Object {$_ -match '^(State Machine|Last Sync Error|Time since Last Good Sync Time|Leap Indicator):'}) -join '; '))
    }
    $sources=Read-Docker @('chronyc','-c','-n','sources')
    $selected=@($sources -split '\r?\n' | Where-Object {$_ -match '^\^,\*,'})
    if ($selected.Count -ne 1) {throw 'No unique selected NTS source'}
    $s=$selected[0].Split(',')
    if ($s.Count -lt 7 -or $s[2] -notmatch '^[0-9a-fA-F:.]+$') {throw 'Invalid source report'}
    $ip=$s[2]
    $e.witnessSource=Read-Docker @('chronyc','sourcename',$ip)
    if ($e.witnessSource -notin $p.ntsPeers) {throw 'Witness source not allowed'}
    $packet=Read-Docker @('chronyc','-n','ntpdata',$ip)
    $auth=Read-Docker @('chronyc','-n','authdata')
    $authRows=@($auth -split '\r?\n' | Where-Object {$_ -match ('^\s*'+[regex]::Escape($ip)+'\s+NTS\s+')})
    $q.witnessAuthenticated=$authRows.Count -eq 1 -and $packet -match '(?im)^Authenticated\s*:\s*Yes\s*
    if (-not $q.witnessAuthenticated) {throw 'Witness packet not authenticated'}
    $e.witnessAuthentication='nts'
    $q.reachable=$s[5] -match '^[0-7]{1,3}$' -and (([Convert]::ToInt32($s[5],8) -band 1) -eq 1)
    # Bound Windows-to-VM clock comparison by the measured call interval.
    $before=[datetimeoffset]::UtcNow
    $sw=[Diagnostics.Stopwatch]::StartNew()
    $raw=Read-Docker @('sh','-c','chronyc -c -n tracking && date +%s.%N')
    $sw.Stop()
    $after=[datetimeoffset]::UtcNow
    $rows=$raw -split '\r?\n'
    if ($rows.Count -ne 2) {throw 'Invalid tracking report'}
    $t=$rows[0].Split(',')
    if ($t.Count -ne 14) {throw 'Unknown chrony tracking format'}
    $vmSeconds=Number $rows[1]
    $wallMs=($after-$before).TotalMilliseconds
    if ($wallMs -lt 0 -or [math]::Abs($wallMs-$sw.Elapsed.TotalMilliseconds) -gt 50) {throw 'Host clock changed during observation'}
    $referenceSeconds=Number $t[3]
    $e.driftPpm=Number $t[7]
    $e.skewPpm=Number $t[9]
    # chrony CSV current correction is positive when the local clock is slow.
    $e.containerOffsetMilliseconds=-(Number $t[4])*1000
    $e.ageSeconds=[math]::Max($vmSeconds-$referenceSeconds-$e.containerOffsetMilliseconds/1000, (Number $s[6]))
    $midpoint=($before.ToUnixTimeMilliseconds()+$after.ToUnixTimeMilliseconds())/2
    $e.offsetMilliseconds=$midpoint-$vmSeconds*1000+$e.containerOffsetMilliseconds
    $delay=Number $t[10]; $dispersion=Number $t[11]
    if ($delay -lt 0 -or $dispersion -lt 0) {throw 'Invalid root uncertainty'}
    $e.uncertaintyMilliseconds=($delay/2+$dispersion)*1000+$sw.Elapsed.TotalMilliseconds/2+2+[math]::Max(0,$e.ageSeconds)*$e.skewPpm/1000
    # Both Windows and Linux VM clocks must meet the development quality limit.
    $q.leapNormal=$t[13] -eq 'Normal' -and (Number $t[2]) -ge 1 -and (Number $t[2]) -le 15
    $second=@((Read-Docker @('chronyc','-c','-n','sources')) -split '\r?\n' | Where-Object {$_ -match '^\^,\*,'})
    $q.consistent=[math]::Abs($e.containerOffsetMilliseconds) -le $p.maxOffsetMilliseconds -and $second.Count -eq 1 -and $second[0].Split(',')[2] -ceq $ip -and $t[1] -ceq $ip
    foreach ($key in @('nativeAgeSeconds','ageSeconds','offsetMilliseconds','uncertaintyMilliseconds','skewPpm')) {$q[$key]=$e[$key]}
    $e.state=Get-UtcQualityState $p $q
    Write-Verbose ('Quality checks: '+($q | ConvertTo-Json -Compress))
    $e.reason=if ($e.state -eq 'synchronised') {'native-policy-and-authenticated-witness'} else {'quality-or-freshness-insufficient'}
    if ($q.consistent -and $q.witnessAuthenticated -and $q.leapNormal -and $e.ageSeconds -ge 0 -and $e.ageSeconds -le $p.maxHoldoverSeconds) {$e.lastTrustedSynchronisation=[datetimeoffset]::FromUnixTimeMilliseconds([long]($referenceSeconds*1000)).ToString('o')}
} catch {
    $e.state='unavailable'
    $e.reason='observation-failed-or-unverified'
    Write-Verbose $_.Exception.Message
}
$now=[datetimeoffset]::UtcNow
$elapsed=$observationTimer.Elapsed.TotalSeconds
$e.observedAt=$startedAt.ToString('o')
if ($e.state -eq 'synchronised') {
    $remaining=[math]::Min($p.validForSeconds,[math]::Min($p.maxWitnessAgeSeconds-$e.ageSeconds,$p.maxNativeAgeSeconds-$e.nativeAgeSeconds))-$elapsed
    if ($remaining -le 0 -or [math]::Abs(($now-$startedAt).TotalSeconds-$elapsed) -gt 0.05) {
        $e.state='unavailable'
        $e.reason='observation-expired-or-clock-changed'
    } else {$e.validUntil=$now.AddSeconds($remaining).ToString('o')}
}
$e.trusted=$e.state -eq 'synchronised'
$e | ConvertTo-Json -Depth 5

    if (-not $q.witnessAuthenticated) {throw 'Witness packet not authenticated'}
    $e.witnessAuthentication='nts'
    $q.reachable=$s[5] -match '^[0-7]{1,3}$' -and (([Convert]::ToInt32($s[5],8) -band 1) -eq 1)
    # Bound Windows-to-VM clock comparison by the measured call interval.
    $before=[datetimeoffset]::UtcNow
    $sw=[Diagnostics.Stopwatch]::StartNew()
    $raw=Read-Docker @('sh','-c','chronyc -c -n tracking && date +%s.%N')
    $sw.Stop()
    $after=[datetimeoffset]::UtcNow
    $rows=$raw -split '\r?\n'
    if ($rows.Count -ne 2) {throw 'Invalid tracking report'}
    $t=$rows[0].Split(',')
    if ($t.Count -ne 14) {throw 'Unknown chrony tracking format'}
    $vmSeconds=Number $rows[1]
    $wallMs=($after-$before).TotalMilliseconds
    if ($wallMs -lt 0 -or [math]::Abs($wallMs-$sw.Elapsed.TotalMilliseconds) -gt 50) {throw 'Host clock changed during observation'}
    $referenceSeconds=Number $t[3]
    $e.driftPpm=Number $t[7]
    $e.skewPpm=Number $t[9]
    # chrony CSV current correction is positive when the local clock is slow.
    $e.containerOffsetMilliseconds=-(Number $t[4])*1000
    $e.ageSeconds=[math]::Max($vmSeconds-$referenceSeconds-$e.containerOffsetMilliseconds/1000, (Number $s[6]))
    $midpoint=($before.ToUnixTimeMilliseconds()+$after.ToUnixTimeMilliseconds())/2
    $e.offsetMilliseconds=$midpoint-$vmSeconds*1000+$e.containerOffsetMilliseconds
    $delay=Number $t[10]; $dispersion=Number $t[11]
    if ($delay -lt 0 -or $dispersion -lt 0) {throw 'Invalid root uncertainty'}
    $e.uncertaintyMilliseconds=($delay/2+$dispersion)*1000+$sw.Elapsed.TotalMilliseconds/2+2+[math]::Max(0,$e.ageSeconds)*$e.skewPpm/1000
    # Both Windows and Linux VM clocks must meet the development quality limit.
    $q.leapNormal=$t[13] -eq 'Normal' -and (Number $t[2]) -ge 1 -and (Number $t[2]) -le 15
    $second=@((Read-Docker @('chronyc','-c','-n','sources')) -split '\r?\n' | Where-Object {$_ -match '^\^,\*,'})
    $q.consistent=[math]::Abs($e.containerOffsetMilliseconds) -le $p.maxOffsetMilliseconds -and $second.Count -eq 1 -and $second[0].Split(',')[2] -ceq $ip -and $t[1] -ceq $ip
    foreach ($key in @('nativeAgeSeconds','ageSeconds','offsetMilliseconds','uncertaintyMilliseconds','skewPpm')) {$q[$key]=$e[$key]}
    $e.state=Get-UtcQualityState $p $q
    $e.reason=if ($e.state -eq 'synchronised') {'native-policy-and-authenticated-witness'} else {'quality-or-freshness-insufficient'}
    if ($q.consistent -and $q.witnessAuthenticated -and $q.leapNormal -and $e.ageSeconds -ge 0) {$e.lastTrustedSynchronisation=[datetimeoffset]::FromUnixTimeMilliseconds([long]($referenceSeconds*1000)).ToString('o')}
} catch {
    $e.state='unavailable'
    $e.reason='observation-failed-or-unverified'
    Write-Verbose $_.Exception.Message
}
$now=[datetimeoffset]::UtcNow
$elapsed=$observationTimer.Elapsed.TotalSeconds
$e.observedAt=$startedAt.ToString('o')
if ($e.state -eq 'synchronised') {
    $remaining=[math]::Min($p.validForSeconds,[math]::Min($p.maxWitnessAgeSeconds-$e.ageSeconds,$p.maxNativeAgeSeconds-$e.nativeAgeSeconds))-$elapsed
    if ($remaining -le 0 -or [math]::Abs(($now-$startedAt).TotalSeconds-$elapsed) -gt 0.05) {
        $e.state='unavailable'
        $e.reason='observation-expired-or-clock-changed'
    } else {$e.validUntil=$now.AddSeconds($remaining).ToString('o')}
}
$e.trusted=$e.state -eq 'synchronised'
$e | ConvertTo-Json -Depth 5
