#Requires -Version 7
<#
.SYNOPSIS
Observe installed Desktop maintenance and exercise real maintenance loops in
disposable, network-disabled fixtures. No live backup marker or clock changes.
#>
[CmdletBinding()]
param([switch]$ObservationsOnly,[switch]$RequireComplete)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Unmodified Docker Desktop Linux engine required.' }
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$operations=Join-Path $base 'operations'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$results=[Collections.Generic.List[object]]::new()
$run=[guid]::NewGuid().ToString('N').Substring(0,12)
function Result([string]$Check,[ValidateSet('PASS','FAIL','UNKNOWN')][string]$State,[string]$Evidence) {
    $results.Add([pscustomobject]@{check=$Check;result=$State;evidence=$Evidence})
    Write-Host "$($State): $Check - $Evidence"
}
function Fresh($Observation,[int]$Minutes) {
    $instant=[datetimeoffset]$Observation.observedAt
    $instant -ge [datetimeoffset]::UtcNow.AddMinutes(-$Minutes) -and $instant -le [datetimeoffset]::UtcNow.AddMinutes(1)
}
function Inspect([string]$Project,[string]$Service) {
    $ids=@(docker ps -q --filter "label=com.docker.compose.project=$Project" --filter "label=com.docker.compose.service=$Service")
    if ($ids.Count -ne 1) { throw 'Exactly one running scoped container required.' }
    $c=@(docker inspect $ids[0] | Out-String | ConvertFrom-Json)[0]
    if (-not $c.State.Running -or $c.HostConfig.RestartPolicy.Name -ne 'unless-stopped') { throw 'Container lifecycle mismatch.' }
    $c
}
function AssertWorker($Container) {
    $h=$Container.HostConfig
    if ($h.NetworkMode -ne 'none' -or -not $h.ReadonlyRootfs -or $h.Privileged -or $h.PublishAllPorts -or @($h.CapDrop) -notcontains 'ALL' -or -not @($h.SecurityOpt | Where-Object { $_ -in @('no-new-privileges','no-new-privileges:true') }).Count -or @($Container.Mounts | Where-Object { $_.Destination -match 'docker\.sock' -or $_.Source -match 'docker\.sock' }).Count) { throw 'Worker confinement mismatch.' }
}
function Get-FixtureMount([string]$Relative,[string]$Target) {
    $source=(Resolve-Path -LiteralPath (Join-Path $root $Relative)).Path
    if ($source -match '[,\r\n"]' -or ((Get-Item -LiteralPath $source -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe fixture source.' }
    "type=bind,src=$source,dst=$Target,readonly"
}
function Fixture([string]$Name,[string]$Expected,[scriptblock]$Action) {
    if ($ObservationsOnly) { Result $Name UNKNOWN 'Fixture execution not requested.';return }
    $output=''
    try {
        # Capture native exit status and synthetic diagnostics rather than
        # terminating before the isolated container output is collected.
        $PSNativeCommandUseErrorActionPreference=$false
        # Consume all output; do not publish secrets, container configuration
        # or uncontrolled command diagnostics in the acceptance report.
        $output=(& $Action 2>&1 | Out-String)
        if ($LASTEXITCODE -ne 0 -or $output -notmatch [regex]::Escape($Expected)) { throw 'Fixture did not provide successful completion evidence.' }
        Result $Name PASS $Expected
    } catch {
        # Fixture data and credentials are synthetic. Verbose diagnostics are
        # opt-in; no live container inspection or configuration is printed.
        if ($output) { Write-Verbose (($output -split '\r?\n' | Select-Object -Last 20) -join [Environment]::NewLine) }
        Write-Verbose $_.Exception.Message
        Result $Name FAIL 'Fixture failed; rerun with -Verbose for isolated diagnostics. No live data was mounted.'
    }
}
try {
    if (@(Get-ScheduledTask -TaskName 'NuxtLayers-Desktop-*' -ErrorAction SilentlyContinue).Count) { throw 'Legacy Windows tasks present.' }
    Result 'Windows maintenance task absence' PASS 'No Nuxt Layers Desktop scheduled tasks.'
} catch { Result 'Windows maintenance task absence' FAIL 'Legacy tasks present or inspection failed.' }
$tokenImage=$null
try {
    $c=Inspect 'nuxt-layers-maintenance' 'temporal-token-renewal'
    AssertWorker $c
    $tokenImage=$c.Image
    $status=Get-Content -LiteralPath (Join-Path $operations 'temporal-maintenance/status.json') -Raw | ConvertFrom-Json
    if (-not (Fresh $status 30) -or $status.state -ne 'observed' -or $status.failed -ne 0) { throw 'Token worker stale or degraded.' }
    Result 'Live token worker heartbeat and confinement' PASS 'Fresh successful observation; network disabled; no Docker socket.'
    if ($status.refreshed -gt 0) { Result 'Live credential renewal report' PASS "Worker reported $($status.refreshed) refreshed credential(s); consumer and operator server authorisation remain separate." }
    else { Result 'Live credential renewal report' UNKNOWN 'No credential renewal observed (refreshed=0).' }
} catch { Result 'Live token worker heartbeat and confinement' FAIL 'Worker missing, stale, degraded or confinement mismatch.' }
try {
    $certs=@((& (Join-Path $PSScriptRoot 'get-desktop-credential-health.ps1')) | ConvertFrom-Json)
    if (-not $certs.Count -or @($certs | Where-Object state -ne 'current').Count) { throw 'Certificate health gate failed.' }
    Result 'Live Temporal certificate health' PASS "$($certs.Count) certificate(s) current; rotation not exercised."
} catch { Result 'Live Temporal certificate health' FAIL 'Missing, invalid or renewal-required certificates.' }
foreach ($service in @('postgres-app','postgres-temporal')) {
    $image=$null
    try {
        $db=Inspect 'nuxt-layers-development' $service
        $image=$db.Image
        if ($db.Config.Image -cne $(if ($service -eq 'postgres-app') { 'nuxt-layers/desktop-app-backrest:local' } else { 'nuxt-layers/desktop-temporal-backrest:local' }) -or $db.Config.Env -notcontains 'DESKTOP_BACKUP_SCHEDULER=1') { throw 'Database scheduler overlay missing.' }
        $status=docker exec -u postgres $db.Id cat /backup/.nuxt-layers-maintenance.json | ConvertFrom-Json
        $epoch=[long](docker exec -u postgres $db.Id cat /backup/.nuxt-layers-full-backup.epoch)
        $age=[datetimeoffset]::UtcNow.ToUnixTimeSeconds()-$epoch
        if (-not (Fresh $status 35) -or $age -lt -60 -or $age -gt 90000) { throw 'Stale or invalid database scheduler evidence.' }
        if ($status.state -in @('backup-completed-not-restore-verified','previous-backup-not-restore-verified')) {
            Result "$service live scheduler heartbeat" PASS "Fresh $($status.state) observation."
        } elseif ($status.state -in @('waiting-for-database','waiting-for-initial-operator-backup','backup-running')) {
            Result "$service live scheduler heartbeat" UNKNOWN "Fresh $($status.state) observation; successful scheduling not yet demonstrated."
        } else { throw 'Unexpected or failed scheduler status.' }
    } catch { Result "$service live scheduler heartbeat" FAIL 'Database worker evidence missing, stale, failed or invalid.' }
    try {
        if (-not $image) { throw 'Database unavailable.' }
        docker exec -u postgres $db.Id backrest check | Out-Null
        $info=@((docker exec -u postgres $db.Id backrest --output=json info | Out-String) | ConvertFrom-Json)
        if ($info.Count -ne 1 -or $info[0].name -ne 'desktop' -or $info[0].status.code -ne 0 -or $info[0].cipher -ne 'aes-256-cbc' -or -not @($info[0].backup | Where-Object { $_.type -eq 'full' -and $_.error -eq $false }).Count) { throw 'Encrypted full backup evidence absent.' }
        Result "$service live backup repository" PASS 'pgBackRest check succeeded; encrypted full backup recorded.'
    } catch { Result "$service live backup repository" FAIL 'Repository check or full-backup evidence failed.' }
    if ($image) {
        Fixture "$service isolated scheduled backup and restore" 'PASS: isolated pgBackRest scheduled full backup, duplicate suppression and logical restore.' {
            docker run --rm --pull never --name "nl-maintenance-$run-$service" --label 'nuxt-layers.scope=maintenance-acceptance' --network none --init --security-opt no-new-privileges --memory 1536m --cpus 1 --pids-limit 256 --shm-size 128m --tmpfs '/var/lib/postgresql:rw,nosuid,nodev,size=512m' --tmpfs '/backup:rw,nosuid,nodev,size=256m' --tmpfs '/run/secrets:rw,nosuid,nodev,size=1m' --mount (Get-FixtureMount 'desktop/maintenance/acceptance-database.sh' '/fixture/acceptance.sh') --entrypoint /bin/sh $image -ec 'umask 077; mkdir -p /var/lib/postgresql/18/docker; chown -R postgres:postgres /var/lib/postgresql /backup; chmod 700 /backup; od -An -N32 -tx1 /dev/urandom | tr -d " \n" >/run/secrets/backrest_password; chown postgres:postgres /run/secrets/backrest_password; chmod 400 /run/secrets/backrest_password; tr -d "\r" </fixture/acceptance.sh >/tmp/acceptance.sh; chmod 755 /tmp/acceptance.sh; exec gosu postgres timeout 600 sh /tmp/acceptance.sh'
        }
    } else { Result "$service isolated scheduled backup and restore" UNKNOWN 'Installed database image not identified.' }
}
if ($tokenImage) {
    Fixture 'Isolated Temporal renewal and scope' 'PASS: isolated token worker renewed signed scoped credentials twice; invalid namespace rejected.' {
        docker run --rm --pull never --name "nl-maintenance-$run-token" --label 'nuxt-layers.scope=maintenance-acceptance' --network none --init --read-only --cap-drop ALL --security-opt no-new-privileges --memory 512m --cpus 1 --pids-limit 128 --tmpfs '/tmp:rw,nosuid,nodev,size=64m' --tmpfs '/signer:rw,nosuid,nodev,size=1m' --tmpfs '/consumers:rw,nosuid,nodev,size=4m' --tmpfs '/state:rw,nosuid,nodev,size=1m' -e HOME=/tmp -e POWERSHELL_TELEMETRY_OPTOUT=1 -e DOTNET_CLI_TELEMETRY_OPTOUT=1 --mount (Get-FixtureMount 'desktop/temporal/credentials.ps1' '/worker/credentials.ps1') --mount (Get-FixtureMount 'desktop/maintenance/temporal-token-loop.ps1' '/worker/loop.ps1') --mount (Get-FixtureMount 'desktop/maintenance/acceptance-temporal.ps1' '/worker/acceptance.ps1') --entrypoint pwsh $tokenImage -NoLogo -NoProfile -NonInteractive -File /worker/acceptance.ps1
    }
} else { Result 'Isolated Temporal renewal and scope' UNKNOWN 'Installed token worker image not identified.' }
$config=$null
try {
    $config=Get-Content -LiteralPath (Join-Path $operations 'maintenance.json') -Raw | ConvertFrom-Json -AsHashtable
    if ($config.fileBackup) {
        $worker=Inspect 'nuxt-layers-maintenance' 'file-backup'
        AssertWorker $worker
        . (Join-Path $PSScriptRoot 'desktop-file-maintenance-profile.ps1')
        $state=Get-DesktopFileMaintenanceState $config $operations
        if ($state -in @('backup-completed-not-restore-verified','previous-backup-not-restore-verified')) { Result 'Live restic scheduler' PASS 'Fresh successful backup observation.' }
        elseif ($state -eq 'backup-running') { Result 'Live restic scheduler' UNKNOWN 'Backup in progress.' }
        else { throw 'Live file worker evidence degraded or unavailable.' }
    } else { Result 'Live restic scheduler' UNKNOWN 'No approved live source/repository/password profile configured.' }
} catch { Result 'Live restic scheduler' FAIL 'Live file worker configuration, confinement or evidence failed.' }
try {
    if (-not $config) { throw 'Maintenance configuration missing.' }
    $lock=Get-Content -LiteralPath $config.imageLock -Raw | ConvertFrom-Json -AsHashtable
    $resticImage=$lock.RESTIC_IMAGE
    Ensure-DesktopRuntimeImage $resticImage 'RESTIC_IMAGE'
    Fixture 'Isolated restic scheduled backup and restore' 'PASS: isolated restic scheduling, duplicate suppression, integrity, restore and invalid-marker refusal.' {
        docker run --rm --pull never --name "nl-maintenance-$run-file" --label 'nuxt-layers.scope=maintenance-acceptance' --network none --init --read-only --cap-drop ALL --security-opt no-new-privileges --memory 512m --cpus 1 --pids-limit 128 --tmpfs '/tmp:rw,nosuid,nodev,size=64m' --tmpfs '/source:rw,nosuid,nodev,size=1m' --tmpfs '/backup:rw,nosuid,nodev,size=64m' --tmpfs '/state:rw,nosuid,nodev,size=1m' --tmpfs '/run:rw,nosuid,nodev,size=1m' --mount (Get-FixtureMount 'desktop/maintenance/file-backup-loop.sh' '/fixture/loop.sh') --mount (Get-FixtureMount 'desktop/maintenance/acceptance-file.sh' '/fixture/acceptance.sh') --entrypoint sh $resticImage -ec 'tr -d "\r" </fixture/acceptance.sh >/tmp/acceptance.sh; exec timeout 300 sh /tmp/acceptance.sh'
    }
} catch { Result 'Isolated restic scheduled backup and restore' FAIL 'Reviewed dependency or fixture unavailable.' }
Result 'Continuous live polling cadence' UNKNOWN 'Compare fresh observations across at least one real ten-minute token and fifteen-minute database interval; accelerated fixtures exercise restarted worker cycles.'
Result 'Live scheduled backup execution and independent recovery' UNKNOWN 'Fixture recovery does not prove a live scheduled backup, independent custody or live logical/PITR recovery.'
Result 'Temporal server role and namespace enforcement' UNKNOWN 'Offline signature and claims checks do not prove server-side authorisation or live token reload.'
Result 'Temporal certificate rotation' UNKNOWN 'Requires an approved independent rotation drill.'
Result 'Automatic ingress renewal' UNKNOWN 'Use verify-desktop-autonomous-operations.ps1 for the new worker, isolated renewal and protocol evidence.'
Result 'Automatic object backup and restart recovery' UNKNOWN 'Use verify-desktop-autonomous-operations.ps1 and independently verify scheduled provider recovery.'
Result 'Coolify deployment persistence' UNKNOWN 'Requires registered deployment and controlled restart verification.'
Result 'Full operational monitoring' UNKNOWN 'Use verify-desktop-autonomous-operations.ps1 for freshness/failure fixtures and live evidence.'
$results | Format-Table -AutoSize -Wrap | Out-Host
$failed=@($results | Where-Object result -eq 'FAIL').Count
$unknown=@($results | Where-Object result -eq 'UNKNOWN').Count
$passed=@($results | Where-Object result -eq 'PASS').Count
Write-Host "Maintenance acceptance: $passed PASS, $failed FAIL, $unknown UNKNOWN."
if ($failed -or ($RequireComplete -and $unknown)) { throw 'Maintenance acceptance not satisfied.' }
if ($unknown) { Write-Warning 'Partial acceptance only; outstanding gates remain UNKNOWN.' }
