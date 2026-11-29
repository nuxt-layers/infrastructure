#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess,ConfirmImpact='High',DefaultParameterSetName='Tasks')]
param(
    [Parameter(Mandatory,ParameterSetName='Tasks')][switch]$TasksOnly,
    [Parameter(Mandatory,ParameterSetName='Installation')][switch]$DestroyDisposableInstallation,
    [Parameter(ParameterSetName='Installation')][string]$ImageLock
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$taskNames=@('NuxtLayers-Desktop-Maintenance','NuxtLayers-Desktop-CredentialMaintenance','NuxtLayers-Desktop-DatabaseBackup')
$tasks=@(foreach ($name in $taskNames) {
    Get-ScheduledTask -TaskPath '\' -TaskName $name -ErrorAction SilentlyContinue
})
if (@($tasks | Where-Object State -eq 'Running').Count) {
    throw 'A legacy maintenance task is running. Allow it to finish before retirement.'
}
function Remove-LegacyTasks {
    foreach ($task in $tasks) {
        if ($PSCmdlet.ShouldProcess($task.TaskName,'Unregister legacy Desktop maintenance task')) {
            Unregister-ScheduledTask -TaskPath '\' -TaskName $task.TaskName -Confirm:$false
        }
    }
}
if ($TasksOnly) {
    Remove-LegacyTasks
    return
}
# Never target a remote engine, native Debian, or an ambient Compose profile.
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or
    (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') {
    throw 'Start the local Docker Desktop Linux engine and select desktop-linux before destruction.'
}
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$projects=@('nuxt-layers-development','nuxt-layers-management','nuxt-layers-support')
$directories=@('development','management','support','ontology','operations')
if ((Test-Path -LiteralPath $base) -and ((Get-Item -LiteralPath $base -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'Infrastructure state root is a reparse point; reconcile manually.'
}
$paths=@(foreach ($name in $directories) {
    $p=Join-Path $base $name
    if (Test-Path -LiteralPath $p) { Get-Item -LiteralPath $p -Force }
})
foreach ($p in $paths) {
    if (-not $p.PSIsContainer -or ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        @(Get-ChildItem -LiteralPath $p.FullName -Force -Recurse | Where-Object { $_.Attributes -band [IO.FileAttributes]::ReparsePoint }).Count) {
        throw 'Unexpected state directory or reparse point. Refusing recursive removal.'
    }
}
# External recovery repositories and their passwords must not be nested in
# a generated directory selected for removal, even in a disposable installation.
$protected=@()
$configuration=Join-Path $base 'operations/maintenance.json'
if (Test-Path -LiteralPath $configuration) {
    $old=Get-Content -LiteralPath $configuration -Raw | ConvertFrom-Json
    foreach ($backup in @($old.fileBackup,$old.objectBackup)) {
        if ($backup) { $protected+=@($backup.repositoryDirectory,$backup.passwordFile,$backup.sourceDirectory) }
    }
}
$external=Join-Path $base 'development/backrest/repositories.env'
if (Test-Path -LiteralPath $external) {
    foreach ($line in Get-Content -LiteralPath $external) {
        if ($line -notmatch "^DESKTOP_(APP|TEMPORAL)_BACKUP_DIR='([^']+)'$") { throw 'Unexpected external repository configuration.' }
        $protected+=$Matches[2]
    }
}
foreach ($target in $protected | Where-Object { $_ }) {
    $full=[IO.Path]::GetFullPath($target)
    foreach ($p in $paths) {
        if ($full.Equals($p.FullName,[StringComparison]::OrdinalIgnoreCase) -or
            $full.StartsWith($p.FullName.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)) {
            throw 'A separately configured recovery path is nested inside the disposable state. Move or reconcile it explicitly before retirement.'
        }
    }
}
# Resolve only the reviewed CLI image used by the existing Desktop installation.
if (-not $ImageLock) {
    $config=Join-Path $base 'operations/maintenance.json'
    if (Test-Path -LiteralPath $config) {
        $ImageLock=(Get-Content -LiteralPath $config -Raw | ConvertFrom-Json).imageLock
    } else {
        $ImageLock=Join-Path $base 'dependencies/images.lock.json'
    }
}
$lock=Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
if ($lock.DOCKER_CLI_IMAGE -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') {
    throw 'Reviewed Desktop CLI digest required to inspect the Coolify daemon directory.'
}
$image=$lock.DOCKER_CLI_IMAGE
docker image inspect $image --format '{{.Id}}' | Out-Null
$containers=@(foreach ($project in $projects) {
    docker ps -aq --no-trunc --filter "label=com.docker.compose.project=$project"
})
$containers+=@(docker ps -aq --no-trunc --filter 'label=nuxt-layers.scope=desktop-coolify-probe')
$containers=@($containers | Sort-Object -Unique)
$volumes=@(foreach ($project in $projects) {
    docker volume ls --filter "label=com.docker.compose.project=$project" --format '{{.Name}}'
})
$networks=@(foreach ($project in $projects) {
    docker network ls --no-trunc --filter "label=com.docker.compose.project=$project" --format '{{.ID}}'
})
# Refuse foreign workloads using any of the target resources. Do not remove
# arbitrary Coolify deployments or other projects, even if they share a network.
foreach ($id in @(docker ps -aq --no-trunc)) {
    if ($id -in $containers) { continue }
    $c=@(docker inspect $id | Out-String | ConvertFrom-Json)[0]
    foreach ($mount in $c.Mounts) {
        $source=[string]$mount.Source
        if (($mount.Type -eq 'volume' -and $mount.Name -in $volumes) -or
            ($mount.Type -eq 'bind' -and ($source -eq '/data/coolify' -or $source.StartsWith('/data/coolify/') -or
                ($source -and '/data/coolify'.StartsWith($source.TrimEnd('/')+'/'))))) {
            throw 'A non-target container uses the Desktop installation storage. Reconcile it explicitly first.'
        }
    }
    foreach ($n in $c.NetworkSettings.Networks.PSObject.Properties) {
        if ($n.Value.NetworkID -in $networks) { throw 'A non-target container uses a Desktop project network. Reconcile it explicitly first.' }
    }
}
# Inspect ownership without creating a missing daemon bind directory.
$probe='set -eu; if test -z "$(ls -A /target)"; then exit 0; fi; test -f /target/.nuxt-layers-desktop; test "$(cat /target/.nuxt-layers-desktop)" = nuxt-layers-desktop-v1'
docker run --rm --network none --read-only --cap-drop ALL --cap-add DAC_OVERRIDE --mount 'type=bind,src=/data/coolify,dst=/target,readonly' --entrypoint sh $image -ec $probe
Write-Host "Planned removal: $($tasks.Count) legacy tasks, $($containers.Count) containers, $($volumes.Count) project volumes, $($networks.Count) project networks, $($paths.Count) protected local state directories, and the marked Desktop Coolify daemon directory contents."
Write-Host 'Independent backup directories, dependency cache, images, other projects, native Debian and Windows security settings are excluded.'
if (-not $PSCmdlet.ShouldProcess('Disposable Nuxt Layers Docker Desktop installation','Permanently remove project resources, generated credentials and marked Coolify data')) { return }
# Do not allow task execution during destruction.
foreach ($task in $tasks) {
    $current=Get-ScheduledTask -TaskPath '\' -TaskName $task.TaskName
    if ($current.State -eq 'Running') { throw 'A maintenance task started during preflight. Retry after completion.' }
    Unregister-ScheduledTask -TaskPath '\' -TaskName $task.TaskName -Confirm:$false
}
foreach ($id in $containers) { docker rm -f $id | Out-Null }
foreach ($volume in $volumes) { docker volume rm $volume | Out-Null }
foreach ($network in $networks) { docker network rm $network | Out-Null }
# Only the marked daemon directory is mounted. Never mount the daemon root.
$purge=$probe+'; find /target -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +; test -z "$(ls -A /target)"'
docker run --rm --network none --read-only --cap-drop ALL --cap-add DAC_OVERRIDE --mount 'type=bind,src=/data/coolify,dst=/target' --entrypoint sh $image -ec $purge
foreach ($p in $paths) { Remove-Item -LiteralPath $p.FullName -Recurse -Force }
Write-Host 'Disposable Desktop installation retired. Do not run the legacy start-desktop-stack command until replacement maintenance is available.'
