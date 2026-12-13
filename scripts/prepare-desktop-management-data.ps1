#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,[switch]$AcceptManagementAuthority,[switch]$AcceptManagementStorageMigration)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptManagementAuthority) { throw 'Explicit management authority required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$lock=Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
$image=$lock.DOCKER_CLI_IMAGE
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
Assert-DesktopRuntimeImage $image 'DOCKER_CLI_IMAGE'
$project='nuxt-layers-management'
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$management=Join-Path $base 'management'
$dataVolume='nuxt-layers-management_daemon_data'
$backupVolume='nuxt-layers-management_daemon_backups'
$existing=@(docker volume ls --format '{{.Name}}')
$legacyIds=@()
foreach ($id in @(docker ps -aq --no-trunc)) {
    $c=@(docker inspect $id | Out-String | ConvertFrom-Json)[0]
    $legacy=@($c.Mounts | Where-Object { $_.Type -eq 'bind' -and ($_.Source -eq '/data/coolify' -or $_.Source.StartsWith('/data/coolify/')) })
    if ($legacy.Count) {
        if ($c.Config.Labels.'com.docker.compose.project' -cne $project -or $c.Config.Labels.'com.docker.compose.service' -notin @('coolify','management-host')) { throw 'Existing deployment uses legacy daemon path; preserve and reconcile before migration.' }
        $legacyIds+=$c
    }
}
foreach ($suffix in @('ssh','applications','databases','services','backups','images','management_data')) {
    $name="$($project)_$suffix"
    if ($name -in $existing) {
        $nonempty=(docker run --rm --network none --read-only --mount "type=volume,src=$name,dst=/old,readonly" --entrypoint sh $image -ec 'if test -n "$(ls -A /old)"; then echo nonempty; fi' | Out-String).Trim()
        if ($nonempty -eq 'nonempty') { throw 'Earlier named management data exists; reconcile explicitly.' }
    }
}
if ($legacyIds.Count -and (-not $AcceptManagementStorageMigration -or (Test-Path -LiteralPath (Join-Path $management 'registration.json')))) { throw 'Existing legacy management storage requires explicit migration approval and no previously registered deployment.' }
foreach ($spec in @(@{name=$dataVolume;key='daemon_data'},@{name=$backupVolume;key='daemon_backups'})) {
    if ($spec.name -notin $existing) {
        docker volume create --label "com.docker.compose.project=$project" --label "com.docker.compose.volume=$($spec.key)" $spec.name | Out-Null
    }
    $v=@(docker volume inspect $spec.name | Out-String | ConvertFrom-Json)[0]
    if ($v.Driver -ne 'local' -or $v.Labels.'com.docker.compose.project' -cne $project -or $v.Labels.'com.docker.compose.volume' -cne $spec.key -or $v.Mountpoint -cne "/var/lib/docker/volumes/$($spec.name)/_data") { throw 'Unexpected management volume identity or daemon mountpoint.' }
}
# Independently verify the exact daemon path the upstream translator uses
# before stopping the previous control plane.
$marker=[guid]::NewGuid().ToString('N')
$path="/var/lib/docker/volumes/$dataVolume/_data"
docker run --rm --network none --read-only --mount "type=volume,src=$dataVolume,dst=/data" --entrypoint sh $image -ec 'set -C; printf "%s" "$1" >"/data/.path-probe-$1"' sh $marker
try {
    $actual=(docker run --rm --network none --read-only --mount "type=bind,src=$path,dst=/data,readonly" --entrypoint sh $image -ec 'cat "/data/.path-probe-$1"' sh $marker | Out-String).Trim()
    if ($actual -cne $marker) { throw 'Named-volume daemon bind is not independently visible.' }
} finally {
    docker run --rm --network none --read-only --mount "type=volume,src=$dataVolume,dst=/data" --entrypoint sh $image -ec 'test "$(cat "/data/.path-probe-$1")" = "$1"; rm "/data/.path-probe-$1"' sh $marker
}
$script=Get-Content -LiteralPath (Join-Path $PSScriptRoot '../desktop/management/prepare-persistent-data.sh') -Raw
$script=$script.Replace("`r`n","`n").Replace("`r","`n")
$mounts=@('--mount',"type=volume,src=$dataVolume,dst=/desktop-data",'--mount',"type=volume,src=$backupVolume,dst=/backup-data")
$stopped=@()
try {
    if ($legacyIds.Count) {
        # Classify without changing the old directory, then repeat the same
        # check inside the migration container after stopping its writers.
        $legacyKind=(docker run --rm --network none --read-only --mount 'type=bind,src=/data/coolify,dst=/legacy,readonly' --entrypoint sh $image -ec $script sh --classify-only | Out-String).Trim()
        if ($legacyKind -notin @('marked','empty-scaffold')) { throw 'Unexpected legacy storage classification.' }
        if ($legacyKind -eq 'empty-scaffold') { Write-Host 'Legacy path contains only empty known bind directories; no old files will be copied or deleted.' }
        foreach ($c in ($legacyIds | Sort-Object { if ($_.Config.Labels.'com.docker.compose.service' -eq 'coolify') { 0 } else { 1 } })) {
            if ($c.State.Running) { docker stop --time 60 $c.Id | Out-Null; $stopped+=$c.Id }
        }
        $mounts+=@('--mount','type=bind,src=/data/coolify,dst=/legacy,readonly')
    }
    docker run --rm --network none --read-only @mounts --entrypoint sh $image -ec $script
    $actual=(docker run --rm --network none --read-only --mount "type=bind,src=$path/nuxt-layers-probe,dst=/probe,readonly" --entrypoint sh $image -ec 'cat /probe/index.html' | Out-String).Trim()
    if ($actual -cne 'nuxt-layers-desktop-bind-probe-v1') { throw 'Persistent daemon-path content not visible.' }
    Write-Host 'Persistent Coolify volume path prepared and independently verified. Existing legacy files retained.'
} catch {
    foreach ($id in $stopped) { try { docker start $id | Out-Null } catch { Write-Warning 'Previous control-plane container requires operator restart.' } }
    throw
}
