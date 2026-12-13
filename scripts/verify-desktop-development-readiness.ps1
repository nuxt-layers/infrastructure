#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Certificates','Capture','VerifyStopped','VerifyRestarted')][string]$Operation)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$operations=Join-Path $base 'operations'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$recordPath=Join-Path $operations 'development-readiness-lifecycle.json'
$certificateRecord=Join-Path $operations 'development-readiness-certificates.json'
if (-not (Test-Path -LiteralPath $operations -PathType Container)) { throw 'Existing protected Desktop installation required.' }
function Save-Record($Record) {
    [IO.File]::WriteAllText("$recordPath.next",($Record | ConvertTo-Json -Depth 12))
    [IO.File]::Move("$recordPath.next",$recordPath,$true)
}
function Assert-NoTasks {
    if (@(Get-ScheduledTask -TaskName 'NuxtLayers-Desktop-*' -ErrorAction SilentlyContinue).Count) { throw 'Legacy Windows maintenance tasks present.' }
}
Assert-NoTasks
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux') { throw 'Unmodified desktop-linux context required.' }
if ($Operation -eq 'VerifyStopped') {
    $record=Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json -AsHashtable
    if ($record.phase -ne 'captured') { throw 'Capture the running baseline first.' }
    $running=@(Get-Process | Where-Object ProcessName -match '^(Docker Desktop|com\.docker\.backend|com\.docker\.build|docker-agent|vpnkit)$')
    if ($running.Count) { throw 'Docker Desktop application/backend processes remain running.' }
    # Query only; never terminate processes or shut down other WSL workloads.
    $wsl=((& wsl.exe --list --verbose) | Out-String).Replace([string][char]0,'')
    $dockerDistros=@($wsl -split '\r?\n' | Where-Object { $_ -match '^\s*\*?\s*docker-desktop(?:-data)?\s+' })
    if (-not $dockerDistros.Count -or @($dockerDistros | Where-Object { $_ -notmatch '^\s*\*?\s*docker-desktop(?:-data)?\s+Stopped\s+\d+\s*$' }).Count) { throw 'Docker WSL shutdown not established; inspect wsl --list --verbose.' }
    $PSNativeCommandUseErrorActionPreference=$false
    docker --context desktop-linux info --format '{{.ServerVersion}}' 2>$null | Out-Null
    if ($LASTEXITCODE -eq 0) { throw 'Docker engine still responds.' }
    $PSNativeCommandUseErrorActionPreference=$true
    $record.phase='stopped-observed'
    $record.stoppedAt=[datetimeoffset]::UtcNow.ToString('o')
    Save-Record $record
    Write-Host 'PASS: Docker Desktop engine unavailable, application/backend processes absent, Docker WSL distribution not running; no Windows maintenance tasks. Other WSL workloads and cached memory are not asserted.'
    return
}
if ((docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$config=Get-Content -LiteralPath (Join-Path $operations 'maintenance.json') -Raw | ConvertFrom-Json -AsHashtable
$lock=Get-Content -LiteralPath $config.imageLock -Raw | ConvertFrom-Json -AsHashtable
function Find-Container($Project,$Service) {
    $ids=@(docker ps -q --no-trunc --filter "label=com.docker.compose.project=$Project" --filter "label=com.docker.compose.service=$Service")
    if ($ids.Count -ne 1) { throw "Missing or duplicate running service: $Project/$Service" }
    $ids[0]
}
function Snapshot {
    $rows=@((& (Join-Path $PSScriptRoot 'get-desktop-status.ps1')) | ConvertFrom-Json)
    if ($rows.Count -lt 15 -or @($rows | Where-Object state -notin @('container-healthy','running-unverified')).Count) { throw 'Expected Desktop services are missing or degraded.' }
    $containers=@(foreach ($row in $rows) {
        $id=Find-Container $row.project $row.service
        $c=(docker inspect --format '{"id":{{json .Id}},"started":{{json .State.StartedAt}},"policy":{{json .HostConfig.RestartPolicy.Name}}}' $id) | ConvertFrom-Json
        if ($c.policy -ne 'unless-stopped') { throw 'Unexpected restart policy.' }
        @{project=$row.project;service=$row.service;id=$c.id;started=$c.started}
    })
    $volumes=@(foreach ($name in @('nuxt-layers-management_daemon_data','nuxt-layers-management_daemon_backups')) {
        $v=docker volume inspect --format '{"name":{{json .Name}},"created":{{json .CreatedAt}},"project":{{json (index .Labels "com.docker.compose.project")}}}' $name | ConvertFrom-Json
        if ($v.project -ne 'nuxt-layers-management' -or -not $v.created) { throw 'Unexpected management volume identity.' }
        @{name=$v.name;created=$v.created}
    })
    $management=Find-Container 'nuxt-layers-management' 'management-host'
    $fingerprint=(docker exec $management ssh-keygen -l -f /host-keys/ssh_host_ed25519_key.pub | Out-String).Trim().Split(' ')[1]
    if ($fingerprint -notmatch '^SHA256:[A-Za-z0-9+/]+$') { throw 'Invalid management host public fingerprint.' }
    $probe=(docker exec $management cat /data/coolify/nuxt-layers-probe/index.html | Out-String).Trim()
    if ($probe -cne 'nuxt-layers-desktop-bind-probe-v1' -or (docker exec $management cat /data/coolify/.nuxt-layers-persistent-v1 | Out-String).Trim() -cne 'nuxt-layers-desktop-persistent-v1' -or (docker exec $management cat /data/coolify/backups/.nuxt-layers-persistent-v1 | Out-String).Trim() -cne 'nuxt-layers-desktop-persistent-v1') { throw 'Persistent management content absent.' }
    @{containers=$containers;volumes=$volumes;fingerprint=$fingerprint;probe=$probe}
}
if ($Operation -eq 'Capture') {
    & (Join-Path $PSScriptRoot 'verify-desktop-consumer-contract.ps1')
    & (Join-Path $PSScriptRoot 'verify-development.ps1')
    & (Join-Path $PSScriptRoot 'verify-desktop-support.ps1')
    $record=@{phase='captured';capturedAt=[datetimeoffset]::UtcNow.ToString('o');before=(Snapshot)}
    Save-Record $record
    Write-Host 'PASS: running lifecycle baseline captured. Quit Docker Desktop normally, then execute VerifyStopped. Do not rerun provisioning.'
    return
}
if ($Operation -eq 'VerifyRestarted') {
    $record=Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json -AsHashtable
    if ($record.phase -ne 'stopped-observed') { throw 'A completed shutdown observation is required.' }
    $after=Snapshot
    $before=$record.before
    if ($before.containers.Count -ne $after.containers.Count) { throw 'Container set changed.' }
    foreach ($old in $before.containers) {
        $match=@($after.containers | Where-Object { $_.project -eq $old.project -and $_.service -eq $old.service })
        if ($match.Count -ne 1 -or $match[0].id -cne $old.id -or [datetimeoffset]$match[0].started -le [datetimeoffset]$old.started -or [datetimeoffset]$match[0].started -lt ([datetimeoffset]$record.stoppedAt).AddSeconds(-1)) { throw "Service did not restart in place: $($old.service)" }
    }
    foreach ($old in $before.volumes) {
        $match=@($after.volumes | Where-Object name -eq $old.name)
        if ($match.Count -ne 1 -or $match[0].created -cne $old.created) { throw 'Persistent management volume identity changed.' }
    }
    if ($after.fingerprint -cne $before.fingerprint -or $after.probe -cne $before.probe) { throw 'Management identity or probe content changed.' }
    # Let Docker-owned workers publish actual post-start evidence, not merely
    # a pre-shutdown heartbeat retained on disk.
    $fresh=$false
    for ($i=0;$i -lt 90;$i++) {
        try {
            $monitor=Get-Content -LiteralPath (Join-Path $operations 'monitor/status.json') -Raw | ConvertFrom-Json
            $token=Get-Content -LiteralPath (Join-Path $operations 'temporal-maintenance/status.json') -Raw | ConvertFrom-Json
            $ingress=Get-Content -LiteralPath (Join-Path $operations 'ingress-maintenance/status.json') -Raw | ConvertFrom-Json
            $object=Get-Content -LiteralPath (Join-Path $base 'development/object-control/status.json') -Raw | ConvertFrom-Json
            $observations=@($monitor,$token,$ingress,$object)
            foreach ($service in @('postgres-app','postgres-temporal')) {
                $id=Find-Container 'nuxt-layers-development' $service
                $observations+=@(docker exec -u postgres $id cat /backup/.nuxt-layers-maintenance.json | ConvertFrom-Json)
            }
            if ($config.fileBackup) { $observations+=@(Get-Content -LiteralPath (Join-Path $operations 'file-maintenance/status.json') -Raw | ConvertFrom-Json) }
            $new=@($observations | Where-Object { [datetimeoffset]$_.observedAt -ge [datetimeoffset]$record.stoppedAt -and [datetimeoffset]$_.observedAt -le [datetimeoffset]::UtcNow.AddMinutes(1) })
            if ($new.Count -eq $observations.Count -and $monitor.outcome -eq 'observed-not-full-readiness' -and $token.state -eq 'observed' -and $ingress.state -eq 'desired-written-not-protocol-verified') { $fresh=$true;break }
        } catch {}
        Start-Sleep -Seconds 2
    }
    if (-not $fresh) { throw 'Post-restart worker observations did not establish readiness.' }
    & (Join-Path $PSScriptRoot 'verify-desktop-maintenance.ps1') -ObservationsOnly
    & (Join-Path $PSScriptRoot 'verify-desktop-autonomous-operations.ps1') -ObservationsOnly
    & (Join-Path $PSScriptRoot 'verify-development.ps1')
    $record.phase='restart-verified'
    $record.restartedAt=[datetimeoffset]::UtcNow.ToString('o')
    $record.after=$after
    Save-Record $record
    Write-Host 'PASS: same scoped containers restarted without reprovisioning; persistent Coolify volumes, probe and SSH identity survived; fresh Docker-owned maintenance evidence. Full installation acceptance remains deferred.'
    if (Test-Path -LiteralPath $certificateRecord -PathType Leaf) {
        $evidence=Get-Content -LiteralPath $certificateRecord -Raw | ConvertFrom-Json
        if ($evidence.temporalRotationStaging -eq 'PASS' -and $evidence.isolatedIngressHotReload -eq 'PASS') {
            Write-Host 'Development-readiness lifecycle and certificate evidence recorded for owner review. See the deferred acceptance register.'
        }
    }
    return
}
# Remove only previous local certificate acceptance evidence before rerun.
# A failed rerun must not leave a stale PASS as the latest record.
if (Test-Path -LiteralPath $certificateRecord) { Remove-Item -LiteralPath $certificateRecord -Force }
& (Join-Path $PSScriptRoot 'verify-desktop-consumer-contract.ps1')
# Certificates: network-disabled Temporal staging and a separate internal
# Traefik fixture network with no published ports or live provider mounts.
$image=(Get-Content -LiteralPath (Join-Path $operations 'temporal-maintenance/image.txt') -Raw).Trim()
Assert-DesktopRuntimeImage $image 'MAINTENANCE_IMAGE' 'mcr.microsoft.com/dotnet/sdk:10.0'
Assert-DesktopRuntimeImage $lock.TRAEFIK_IMAGE 'TRAEFIK_IMAGE'
function Bind($Source,$Target,[switch]$Write) {
    $p=(Resolve-Path -LiteralPath $Source).Path
    if ($p -match '[,\r\n"]' -or ((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe fixture mount.' }
    $mode=if ($Write) { '' } else { ',readonly' }
    "type=bind,src=$p,dst=$Target$mode"
}
$run=[guid]::NewGuid().ToString('N')
$prefix="nl-readiness-$($run.Substring(0,12))"
$common=@('--rm','--pull','never','--init','--read-only','--cap-drop','ALL','--security-opt','no-new-privileges','--memory','512m','--cpus','1','--pids-limit','128','--tmpfs','/tmp:rw,nosuid,nodev,size=64m','-e','HOME=/tmp','-e','POWERSHELL_TELEMETRY_OPTOUT=1','--label','nuxt-layers.scope=readiness-acceptance')
$temporalMounts=@('--mount',(Bind (Join-Path $root 'desktop/temporal/credentials.ps1') '/worker/credentials.ps1'),'--mount',(Bind (Join-Path $root 'desktop/temporal/rotation-stage.ps1') '/worker/rotation-stage.ps1'),'--mount',(Bind (Join-Path $root 'desktop/maintenance/acceptance-temporal-rotation.ps1') '/worker/acceptance.ps1'))
docker run @common --name "$prefix-temporal" --network none @temporalMounts --entrypoint pwsh $image -NoLogo -NoProfile -NonInteractive -File /worker/acceptance.ps1
$dir=Join-Path $operations $prefix
$null=New-Item -ItemType Directory -Path $dir
$network=$null
$owned=@()
try {
    $support=Bind $dir /support -Write
    $configure=Bind (Join-Path $root 'scripts/configure-desktop-ingress.ps1') /worker/configure.ps1
    $prepare=Bind (Join-Path $root 'desktop/maintenance/acceptance-ingress.ps1') /worker/prepare.ps1
    docker run @common --name "$prefix-prepare" --network none --mount $support --mount $configure --mount $prepare -e NUXT_LAYERS_INGRESS_WORKER=1 --entrypoint pwsh $image -NoLogo -NoProfile -NonInteractive -File /worker/prepare.ps1 -PrepareHotReload
    $network=(docker network create --internal --label 'nuxt-layers.scope=readiness-acceptance' "$prefix-network" | Out-String).Trim()
    $siteId=Find-Container 'nuxt-layers-support' 'site'
    $siteImage=(docker inspect --format '{{.Image}}' $siteId).Trim()
    if ($siteImage -notmatch '^sha256:[a-f0-9]{64}$') { throw 'Existing site image required.' }
    $site=(docker run -d --pull never --name "$prefix-site" --label 'nuxt-layers.scope=readiness-acceptance' --network $network --network-alias site --memory 128m --pids-limit 64 --mount (Bind (Join-Path $root 'desktop/support/site.conf') '/etc/nginx/conf.d/default.conf') $siteImage | Out-String).Trim()
    $owned+=$site
    $proxy=(docker run -d --pull never --name "$prefix-proxy" --label 'nuxt-layers.scope=readiness-acceptance' --network $network --network-alias proxy --memory 256m --pids-limit 128 --mount (Bind (Join-Path $dir 'routes') '/dynamic-config') --mount (Bind (Join-Path $dir 'certificates') '/certificates') $lock.TRAEFIK_IMAGE --entrypoints.websecure.address=:8443 --providers.file.directory=/dynamic-config --providers.file.watch=true --api=false --global.checknewversion=false --global.sendanonymoususage=false | Out-String).Trim()
    $owned+=$proxy
    $started=(docker inspect --format '{{.State.StartedAt}}' $proxy).Trim()
    function Probe {
        $manifest=Get-Content -LiteralPath (Join-Path $dir 'routes.json') -Raw | ConvertFrom-Json
        $leaf=$manifest.routes[0].certificate
        if ($leaf -notmatch '^cert-[a-f0-9]{32}$') { throw 'Invalid synthetic leaf reference.' }
        $cert=[Security.Cryptography.X509Certificates.X509Certificate2]::CreateFromPem([IO.File]::ReadAllText((Join-Path $dir "certificates/$leaf.crt")))
        try { $thumb=$cert.GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256) } finally { $cert.Dispose() }
        docker run @common --network $network --mount (Bind (Join-Path $dir 'authority/ca.crt') '/trust/ca.crt') --mount (Bind (Join-Path $root 'desktop/maintenance/acceptance-ingress-probe.ps1') '/worker/probe.ps1') -e "EXPECTED_LEAF=$thumb" --entrypoint pwsh $image -NoLogo -NoProfile -NonInteractive -File /worker/probe.ps1 | Out-Host
        $thumb
    }
    $before=Probe
    $caHash=(Get-FileHash (Join-Path $dir 'authority/ca.crt')).Hash
    docker run @common --name "$prefix-renew" --network none --mount $support --mount $configure -e NUXT_LAYERS_INGRESS_WORKER=1 --entrypoint pwsh $image -NoLogo -NoProfile -NonInteractive -File /worker/configure.ps1 -WorkerDirectory /support | Out-Null
    $after=Probe
    if ($after -ceq $before -or (Get-FileHash (Join-Path $dir 'authority/ca.crt')).Hash -cne $caHash -or (docker inspect --format '{{.State.StartedAt}}' $proxy).Trim() -cne $started) { throw 'Hot reload did not change served leaf in place under the same CA.' }
    Write-Host 'PASS: isolated Traefik served original and renewed trusted leaf fingerprints and HTTP route without proxy restart.'
} finally {
    foreach ($id in $owned) {
        if ($id -match '^[a-f0-9]{64}$') { docker rm -f $id | Out-Null }
    }
    if ($network -match '^[a-f0-9]{64}$') { docker network rm $network | Out-Null }
    Remove-Item -LiteralPath $dir -Recurse -Force
}
$evidence=@{observedAt=[datetimeoffset]::UtcNow.ToString('o');temporalRotationStaging='PASS';isolatedIngressHotReload='PASS'}
[IO.File]::WriteAllText("$certificateRecord.next",($evidence | ConvertTo-Json))
[IO.File]::Move("$certificateRecord.next",$certificateRecord,$true)
Write-Host 'Certificate development acceptance passed. Live consumer reconnection and live route hot reload remain integration gates.'
