#Requires -Version 7
[CmdletBinding()]
param([switch]$ObservationsOnly,[switch]$RequireComplete)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$config=Get-Content -LiteralPath (Join-Path $base 'operations/maintenance.json') -Raw | ConvertFrom-Json -AsHashtable
$lock=Get-Content -LiteralPath $config.imageLock -Raw | ConvertFrom-Json -AsHashtable
$results=[Collections.Generic.List[object]]::new()
$run=[guid]::NewGuid().ToString('N').Substring(0,12)
function Result($Check,$State,$Evidence) {
    $results.Add([pscustomobject]@{check=$Check;result=$State;evidence=$Evidence})
    Write-Host "$($State): $Check - $Evidence"
}
function ReadFresh($Path,$Minutes) {
    $o=Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
    $at=[datetimeoffset]$o.observedAt
    if ($at -lt [datetimeoffset]::UtcNow.AddMinutes(-$Minutes) -or $at -gt [datetimeoffset]::UtcNow.AddMinutes(1)) { throw 'Stale or future evidence.' }
    $o
}
function Scoped($Project,$Service) {
    $ids=@(docker ps -q --filter "label=com.docker.compose.project=$Project" --filter "label=com.docker.compose.service=$Service")
    if ($ids.Count -ne 1) { throw 'Exactly one scoped running service required.' }
    $c=@(docker inspect $ids[0] | Out-String | ConvertFrom-Json)[0]
    if (-not $c.State.Running -or $c.HostConfig.RestartPolicy.Name -ne 'unless-stopped') { throw 'Lifecycle mismatch.' }
    $c
}
function Get-FixtureMount($Path,$Target) {
    $source=(Resolve-Path -LiteralPath (Join-Path $root $Path)).Path
    if ($source -match '[,\r\n"]' -or ((Get-Item -LiteralPath $source -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe fixture mount.' }
    "type=bind,src=$source,dst=$Target,readonly"
}
function Fixture($Name,$Expected,[scriptblock]$Action) {
    if ($ObservationsOnly) { Result $Name UNKNOWN 'Fixture execution not requested.';return }
    $output=''
    try {
        $PSNativeCommandUseErrorActionPreference=$false
        $output=(& $Action 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0 -or $output -notmatch [regex]::Escape($Expected)) { throw 'No successful fixture evidence.' }
        Result $Name PASS $Expected
    } catch {
        Write-Verbose $output
        Result $Name FAIL 'Isolated fixture failed; inspect synthetic diagnostics with -Verbose.'
    }
}
$ingressImage=$null
try {
    $c=Scoped 'nuxt-layers-maintenance' 'ingress-renewal'
    $h=$c.HostConfig
    if ($h.NetworkMode -ne 'none' -or -not $h.ReadonlyRootfs -or $h.Privileged -or @($h.CapDrop) -notcontains 'ALL' -or @($c.Mounts | Where-Object { $_.Destination -match 'docker\.sock' -or $_.Source -match 'docker\.sock' }).Count) { throw 'Ingress worker confinement mismatch.' }
    $ingressImage=$c.Image
    $o=ReadFresh (Join-Path $base 'operations/ingress-maintenance/status.json') 35
    if ($o.state -ne 'desired-written-not-protocol-verified') { throw 'Ingress renewal degraded.' }
    & (Join-Path $PSScriptRoot 'verify-desktop-support.ps1') | Out-Null
    Result 'Live ingress renewal and protocol' PASS 'Fresh worker observation and current exact DNS/TLS probe; due renewal tested separately.'
} catch { Result 'Live ingress renewal and protocol' FAIL 'Missing, stale, degraded or unconfined worker or failed DNS/TLS probe.' }
if ($ingressImage) {
    Fixture 'Isolated ingress due renewal' 'PASS: isolated ingress renewal preserved CA, verified renewed leaf chain and refused concurrent writer.' {
        docker run --rm --pull never --name "nl-operations-$run-ingress" --label 'nuxt-layers.scope=maintenance-acceptance' --network none --init --read-only --cap-drop ALL --security-opt no-new-privileges --memory 512m --cpus 1 --pids-limit 128 --tmpfs '/tmp:rw,nosuid,nodev,size=64m' --tmpfs '/support:rw,nosuid,nodev,size=16m' -e HOME=/tmp -e POWERSHELL_TELEMETRY_OPTOUT=1 -e NUXT_LAYERS_INGRESS_WORKER=1 --mount (Get-FixtureMount 'scripts/configure-desktop-ingress.ps1' '/worker/configure.ps1') --mount (Get-FixtureMount 'desktop/maintenance/acceptance-ingress.ps1' '/worker/acceptance.ps1') --entrypoint pwsh $ingressImage -NoLogo -NoProfile -NonInteractive -File /worker/acceptance.ps1
    }
} else { Result 'Isolated ingress due renewal' UNKNOWN 'Installed ingress image unavailable.' }
$managementImage=$null
try {
    # Fixtures exercise the new built image even when migration has blocked
    # deployment. Never run the old management image's absent harnesses.
    $managementImage=(docker image inspect nuxt-layers/desktop-management:local --format '{{.Id}}' | Out-String).Trim()
    if ($managementImage -notmatch '^sha256:[a-f0-9]{64}
    $hostContainer=Scoped 'nuxt-layers-management' 'management-host'
    $coolify=Scoped 'nuxt-layers-management' 'coolify'
    if (-not $managementImage -or $hostContainer.Image -cne $managementImage) { throw 'New management image not deployed.' }
    foreach ($spec in @(@{name='nuxt-layers-management_daemon_data';target='/data/coolify'},@{name='nuxt-layers-management_daemon_backups';target='/data/coolify/backups'})) {
        $m=@($hostContainer.Mounts | Where-Object { $_.Destination -eq $spec.target -and $_.Name -eq $spec.name -and $_.Type -eq 'volume' })
        if ($m.Count -ne 1) { throw 'Management volume mismatch.' }
    }
    if ($coolify.Config.Image -ne 'nuxt-layers/desktop-coolify:local' -or $coolify.Config.Env -notcontains 'NUXT_LAYERS_DESKTOP_SHARED_DAEMON=1') { throw 'Desktop translation derivative missing.' }
    # Exercise the real application helper with unsaved synthetic server
    # models; never create a server, resource or deployment here.
    $php='require "vendor/autoload.php"; $app=require "bootstrap/app.php"; $app->make(\Illuminate\Contracts\Console\Kernel::class)->bootstrap(); $s=new \App\Models\Server(); $s->ip="management-host"; $f=new \App\Models\Server(); $f->ip="foreign-host"; if (!$s->sharesDevHostDocker() || $f->sharesDevHostDocker() || devHostDockerPath($s,"/data/coolify/applications/fixture")!=="/var/lib/docker/volumes/nuxt-layers-management_daemon_data/_data/applications/fixture" || devHostDockerPath($s,"/data/coolify/backups/fixture")!=="/var/lib/docker/volumes/nuxt-layers-management_daemon_backups/_data/fixture" || devHostDockerPath($f,"/data/coolify/applications/fixture")!=="/data/coolify/applications/fixture") { exit(1); } echo "verified";'
    $translated=(docker exec $coolify.Id php -r $php | Out-String).Trim()
    if ($translated -cne 'verified') { throw 'Coolify path translation not established.' }
    $body=(docker run --rm --pull never --network none --read-only --mount 'type=bind,src=/var/lib/docker/volumes/nuxt-layers-management_daemon_data/_data/nuxt-layers-probe,dst=/probe,readonly' --entrypoint sh $lock.DOCKER_CLI_IMAGE -ec 'cat /probe/index.html' | Out-String).Trim()
    if ($body -cne 'nuxt-layers-desktop-bind-probe-v1') { throw 'Daemon bind content mismatch.' }
    Result 'Coolify persistent volume and scoped translation' PASS 'Actual named volume and helper translation verified; deployed resource persistence separate.'
} catch { Result 'Coolify persistent volume and scoped translation' FAIL 'Management volume, scoped PHP translation or independent bind evidence failed.' }
try {
    $registration=Join-Path $base 'management/registration.json'
    if (-not (Test-Path -LiteralPath $registration)) { Result 'Coolify deployment persistence' UNKNOWN 'Onboarding and deployment probe not yet registered.' }
    else {
        $r=Get-Content -LiteralPath $registration -Raw | ConvertFrom-Json
        if (-not $r.probeVerifiedAt -or -not $r.probeUuid) { Result 'Coolify deployment persistence' UNKNOWN 'Registered probe not yet verified.' }
        else {
            $probe=Invoke-RestMethod -Uri 'http://127.0.0.1:18082/' -NoProxy -MaximumRedirection 0 -TimeoutSec 5
            if ("$probe".Trim() -cne 'nuxt-layers-desktop-bind-probe-v1') { throw 'Deployed probe unavailable.' }
            Result 'Coolify deployment persistence' UNKNOWN 'Current probe served; compare registration and probe after controlled Docker Desktop restart.'
        }
    }
} catch { Result 'Coolify deployment persistence' FAIL 'Registered deployment probe unavailable.' }
try {
    if (-not $managementImage -or -not $hostContainer -or $hostContainer.Image -cne $managementImage) { throw 'New management controller not deployed.' }
    $o=ReadFresh (Join-Path $base 'development/object-control/status.json') 5
    if ($o.state -in @('backup-completed-not-restore-verified','previous-backup-not-restore-verified')) { Result 'Live object scheduler' PASS 'Fresh successful snapshot observation; owner-level restore remains separate.' }
    elseif ($o.state -in @('not-configured','waiting-for-approved-window','backup-running','interrupted-backup-recovered')) { Result 'Live object scheduler' UNKNOWN "Fresh $($o.state) observation; successful live snapshot not established." }
    else { throw 'Object scheduler degraded.' }
} catch { Result 'Live object scheduler' FAIL 'Missing, stale or degraded object controller evidence.' }
try {
    if (-not $managementImage -or -not $hostContainer -or $hostContainer.Image -cne $managementImage) { throw 'New management monitor not deployed.' }
    $o=ReadFresh (Join-Path $base 'operations/monitor/status.json') 5
    if ($o.outcome -ne 'observed-not-full-readiness' -or -not $o.containers -or -not $o.maintenance) { throw 'Monitoring reports degraded or incomplete evidence.' }
    Result 'Live operational monitoring' PASS 'Fresh redacted observations; protocol and recovery assurance remain distinct.'
} catch { Result 'Live operational monitoring' FAIL 'Missing, stale or degraded monitoring evidence.' }
Fixture 'Isolated legacy management storage classification and migration' 'PASS: isolated migration accepted only empty known scaffold or valid marked source, preserved legacy files and refused foreign data.' {
    docker run --rm --pull never --name "nl-operations-$run-migration" --label 'nuxt-layers.scope=maintenance-acceptance' --network none --init --read-only --cap-drop ALL --cap-add CHOWN --cap-add DAC_OVERRIDE --cap-add FOWNER --security-opt no-new-privileges --memory 128m --cpus 1 --pids-limit 64 --tmpfs '/tmp:rw,nosuid,nodev,size=8m' --tmpfs '/legacy:rw,nosuid,nodev,size=8m' --tmpfs '/desktop-data:rw,nosuid,nodev,size=8m' --tmpfs '/backup-data:rw,nosuid,nodev,size=8m' --mount (Get-FixtureMount 'desktop/management/prepare-persistent-data.sh' '/fixture/migration.sh') --mount (Get-FixtureMount 'desktop/maintenance/acceptance-management-migration.sh' '/fixture/acceptance.sh') --entrypoint sh $lock.DOCKER_CLI_IMAGE -ec 'tr -d "\r" </fixture/migration.sh >/tmp/migration.sh; tr -d "\r" </fixture/acceptance.sh >/tmp/acceptance.sh; exec sh /tmp/acceptance.sh'
}
if ($managementImage) {
    foreach ($fixture in @(
        @{name='Isolated object restart recovery state machine';file='acceptance-object-recovery.sh';expected='PASS: isolated object restart-intent state machine refused mismatched identity and foreign resources, then recovered once.'},
        @{name='Isolated monitoring freshness and failures';file='acceptance-monitor.sh';expected='PASS: isolated monitoring rejected stale, future, malformed and missing observations and preserved failure.'}
    )) {
        Fixture $fixture.name $fixture.expected {
            docker run --rm --pull never --name "nl-operations-$run-$($fixture.file.Replace('.sh',''))" --label 'nuxt-layers.scope=maintenance-acceptance' --network none --init --read-only --cap-drop ALL --security-opt no-new-privileges --memory 256m --cpus 1 --pids-limit 128 --tmpfs '/tmp:rw,nosuid,nodev,size=16m' --tmpfs '/object-control:rw,nosuid,nodev,size=4m' --mount (Get-FixtureMount "desktop/maintenance/$($fixture.file)" '/fixture/acceptance.sh') --entrypoint sh $managementImage -ec 'tr -d "\r" </fixture/acceptance.sh >/tmp/acceptance.sh; exec timeout 60 sh /tmp/acceptance.sh'
        }
    }
} else { Result 'Isolated object restart recovery and monitoring' UNKNOWN 'New built management image unavailable.' }
Result 'Real object scheduled snapshot and restoration' UNKNOWN 'Requires an approved live repository/window and independent Storage-owner recovery drill; simulated daemon transitions are not provider proof.'
Result 'Automatic ingress hot-reload of a due live leaf' UNKNOWN 'Current TLS and isolated renewal verified separately; actual due leaf reload requires controlled protocol acceptance.'
$results | Format-Table -AutoSize -Wrap | Out-Host
$fail=@($results | Where-Object result -eq 'FAIL').Count
$unknown=@($results | Where-Object result -eq 'UNKNOWN').Count
$pass=@($results | Where-Object result -eq 'PASS').Count
Write-Host "Autonomous operations: $pass PASS, $fail FAIL, $unknown UNKNOWN."
if ($fail -or ($RequireComplete -and $unknown)) { throw 'Autonomous operations acceptance not satisfied.' }
if ($unknown) { Write-Warning 'Partial acceptance only; outstanding gates remain UNKNOWN.' }
) { throw 'Built management image unavailable.' }
} catch { $managementImage=$null }
try {
    $hostContainer=Scoped 'nuxt-layers-management' 'management-host'
    $coolify=Scoped 'nuxt-layers-management' 'coolify'
    foreach ($spec in @(@{name='nuxt-layers-management_daemon_data';target='/data/coolify'},@{name='nuxt-layers-management_daemon_backups';target='/data/coolify/backups'})) {
        $m=@($hostContainer.Mounts | Where-Object { $_.Destination -eq $spec.target -and $_.Name -eq $spec.name -and $_.Type -eq 'volume' })
        if ($m.Count -ne 1) { throw 'Management volume mismatch.' }
    }
    if ($coolify.Config.Image -ne 'nuxt-layers/desktop-coolify:local' -or $coolify.Config.Env -notcontains 'NUXT_LAYERS_DESKTOP_SHARED_DAEMON=1') { throw 'Desktop translation derivative missing.' }
    # Exercise the real application helper with unsaved synthetic server
    # models; never create a server, resource or deployment here.
    $php='require "vendor/autoload.php"; $app=require "bootstrap/app.php"; $app->make(\Illuminate\Contracts\Console\Kernel::class)->bootstrap(); $s=new \App\Models\Server(); $s->ip="management-host"; $f=new \App\Models\Server(); $f->ip="foreign-host"; if (!$s->sharesDevHostDocker() || $f->sharesDevHostDocker() || devHostDockerPath($s,"/data/coolify/applications/fixture")!=="/var/lib/docker/volumes/nuxt-layers-management_daemon_data/_data/applications/fixture" || devHostDockerPath($s,"/data/coolify/backups/fixture")!=="/var/lib/docker/volumes/nuxt-layers-management_daemon_backups/_data/fixture" || devHostDockerPath($f,"/data/coolify/applications/fixture")!=="/data/coolify/applications/fixture") { exit(1); } echo "verified";'
    $translated=(docker exec $coolify.Id php -r $php | Out-String).Trim()
    if ($translated -cne 'verified') { throw 'Coolify path translation not established.' }
    $body=(docker run --rm --pull never --network none --read-only --mount 'type=bind,src=/var/lib/docker/volumes/nuxt-layers-management_daemon_data/_data/nuxt-layers-probe,dst=/probe,readonly' --entrypoint sh $lock.DOCKER_CLI_IMAGE -ec 'cat /probe/index.html' | Out-String).Trim()
    if ($body -cne 'nuxt-layers-desktop-bind-probe-v1') { throw 'Daemon bind content mismatch.' }
    Result 'Coolify persistent volume and scoped translation' PASS 'Actual named volume and helper translation verified; deployed resource persistence separate.'
} catch { Result 'Coolify persistent volume and scoped translation' FAIL 'Management volume, scoped PHP translation or independent bind evidence failed.' }
try {
    $registration=Join-Path $base 'management/registration.json'
    if (-not (Test-Path -LiteralPath $registration)) { Result 'Coolify deployment persistence' UNKNOWN 'Onboarding and deployment probe not yet registered.' }
    else {
        $r=Get-Content -LiteralPath $registration -Raw | ConvertFrom-Json
        if (-not $r.probeVerifiedAt -or -not $r.probeUuid) { Result 'Coolify deployment persistence' UNKNOWN 'Registered probe not yet verified.' }
        else {
            $probe=Invoke-RestMethod -Uri 'http://127.0.0.1:18082/' -NoProxy -MaximumRedirection 0 -TimeoutSec 5
            if ("$probe".Trim() -cne 'nuxt-layers-desktop-bind-probe-v1') { throw 'Deployed probe unavailable.' }
            Result 'Coolify deployment persistence' UNKNOWN 'Current probe served; compare registration and probe after controlled Docker Desktop restart.'
        }
    }
} catch { Result 'Coolify deployment persistence' FAIL 'Registered deployment probe unavailable.' }
try {
    $o=ReadFresh (Join-Path $base 'development/object-control/status.json') 5
    if ($o.state -in @('backup-completed-not-restore-verified','previous-backup-not-restore-verified')) { Result 'Live object scheduler' PASS 'Fresh successful snapshot observation; owner-level restore remains separate.' }
    elseif ($o.state -in @('not-configured','waiting-for-approved-window','backup-running','interrupted-backup-recovered')) { Result 'Live object scheduler' UNKNOWN "Fresh $($o.state) observation; successful live snapshot not established." }
    else { throw 'Object scheduler degraded.' }
} catch { Result 'Live object scheduler' FAIL 'Missing, stale or degraded object controller evidence.' }
try {
    $o=ReadFresh (Join-Path $base 'operations/monitor/status.json') 5
    if ($o.outcome -ne 'observed-not-full-readiness' -or -not $o.containers -or -not $o.maintenance) { throw 'Monitoring reports degraded or incomplete evidence.' }
    Result 'Live operational monitoring' PASS 'Fresh redacted observations; protocol and recovery assurance remain distinct.'
} catch { Result 'Live operational monitoring' FAIL 'Missing, stale or degraded monitoring evidence.' }
if ($managementImage) {
    foreach ($fixture in @(
        @{name='Isolated object restart recovery state machine';file='acceptance-object-recovery.sh';expected='PASS: isolated object restart-intent state machine refused mismatched identity and foreign resources, then recovered once.'},
        @{name='Isolated monitoring freshness and failures';file='acceptance-monitor.sh';expected='PASS: isolated monitoring rejected stale, future, malformed and missing observations and preserved failure.'}
    )) {
        Fixture $fixture.name $fixture.expected {
            docker run --rm --pull never --name "nl-operations-$run-$($fixture.file.Replace('.sh',''))" --label 'nuxt-layers.scope=maintenance-acceptance' --network none --init --read-only --cap-drop ALL --security-opt no-new-privileges --memory 256m --cpus 1 --pids-limit 128 --tmpfs '/tmp:rw,nosuid,nodev,size=16m' --tmpfs '/object-control:rw,nosuid,nodev,size=4m' --mount (Get-FixtureMount "desktop/maintenance/$($fixture.file)" '/fixture/acceptance.sh') --entrypoint sh $managementImage -ec 'tr -d "\r" </fixture/acceptance.sh >/tmp/acceptance.sh; exec timeout 60 sh /tmp/acceptance.sh'
        }
    }
} else { Result 'Isolated object restart recovery and monitoring' UNKNOWN 'Installed management image unavailable.' }
Result 'Real object scheduled snapshot and restoration' UNKNOWN 'Requires an approved live repository/window and independent Storage-owner recovery drill; simulated daemon transitions are not provider proof.'
Result 'Automatic ingress hot-reload of a due live leaf' UNKNOWN 'Current TLS and isolated renewal verified separately; actual due leaf reload requires controlled protocol acceptance.'
$results | Format-Table -AutoSize -Wrap | Out-Host
$fail=@($results | Where-Object result -eq 'FAIL').Count
$unknown=@($results | Where-Object result -eq 'UNKNOWN').Count
$pass=@($results | Where-Object result -eq 'PASS').Count
Write-Host "Autonomous operations: $pass PASS, $fail FAIL, $unknown UNKNOWN."
if ($fail -or ($RequireComplete -and $unknown)) { throw 'Autonomous operations acceptance not satisfied.' }
if ($unknown) { Write-Warning 'Partial acceptance only; outstanding gates remain UNKNOWN.' }
