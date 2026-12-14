#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess,ConfirmImpact='High',DefaultParameterSetName='Tasks')]
param(
    [Parameter(Mandatory,ParameterSetName='Tasks')][switch]$TasksOnly,
    [Parameter(Mandatory,ParameterSetName='Installation')][switch]$DestroyDisposableInstallation,
    [Parameter(ParameterSetName='Installation')][string]$ImageLock,
    [Parameter(ParameterSetName='Installation')][string]$PreparedPlan,
    [Parameter(ParameterSetName='Installation')][string]$SecurityAssessment,
    [Parameter(ParameterSetName='Installation')][switch]$AcceptSecurityReview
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
$projects=@('nuxt-layers-development','nuxt-layers-management','nuxt-layers-support','nuxt-layers-maintenance')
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
$escrow=Join-Path $base 'development/backrest/recovery-key-directory'
if (Test-Path -LiteralPath $escrow) {
    $keys=Get-Content -LiteralPath $escrow -Raw
    if (-not [IO.Path]::IsPathFullyQualified($keys) -or -not (Test-Path -LiteralPath $keys -PathType Container)) { throw 'Independent recovery key custody unavailable.' }
    foreach ($name in @('app-password','temporal-password')) {
        $original=Join-Path $base "development/backrest/$name"
        $copy=Join-Path $keys $name
        if (-not (Test-Path -LiteralPath $copy -PathType Leaf) -or (Get-FileHash -LiteralPath $original -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash) { throw 'Recovery key copy missing or differs. Preserve backup custody before retirement.' }
    }
    $protected+=$keys
}
$external=Join-Path $base 'development/backrest/repositories.env'
if (Test-Path -LiteralPath $external) {
    if (-not (Test-Path -LiteralPath $escrow)) { throw 'External database repositories require separately retained and verified recovery keys before retirement.' }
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
# Installed runtime locks hold the exact prepared local provider image ID.
if ($lock.DOCKER_CLI_IMAGE -match '^sha256:[a-f0-9]{64}$') {
    . (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
    Assert-DesktopRuntimeImage $lock.DOCKER_CLI_IMAGE 'DOCKER_CLI_IMAGE'
} elseif ($lock.DOCKER_CLI_IMAGE -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') {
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
$persistentManagement='nuxt-layers-management_daemon_data' -in $volumes -or 'nuxt-layers-management_daemon_backups' -in $volumes
if (Test-Path -LiteralPath (Join-Path $base 'development/object-control/profile.json')) { throw 'Autonomous object schedule configured. Explicitly suspend and reconcile its controller and independent recovery profile before retiring.' }
if (Test-Path -LiteralPath (Join-Path $base 'development/object-control/write.guard')) { throw 'Object writer is active or interrupted; reconcile before retirement.' }
$volumePaths=@(foreach ($v in $volumes) { docker volume inspect --format '{{.Mountpoint}}' $v })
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
        $sharedVolumePath=@($volumePaths | Where-Object { $source -and ($_ -eq $source -or $source.StartsWith($_.TrimEnd('/')+'/') -or $_.StartsWith($source.TrimEnd('/')+'/')) }).Count
        if (($mount.Type -eq 'bind' -and $sharedVolumePath) -or ($mount.Type -eq 'volume' -and $mount.Name -in $volumes) -or
            ($mount.Type -eq 'bind' -and ($source -eq '/data/coolify' -or $source.StartsWith('/data/coolify/') -or
                ($source -and '/data/coolify'.StartsWith($source.TrimEnd('/')+'/'))))) {
            throw 'A non-target container uses the Desktop installation storage. Reconcile it explicitly first.'
        }
    }
    foreach ($n in $c.NetworkSettings.Networks.PSObject.Properties) {
        if ($n.Value.NetworkID -in $networks) { throw 'A non-target container uses a Desktop project network. Reconcile it explicitly first.' }
    }
}
# Docker Desktop can recreate missing bind directories when containers restart.
# An unmarked directory is eligible ONLY if every entry is one of the six
# expected empty bind directories (or the directory itself is empty).
# Non-empty, unexpected or symbolic-link entries are refused.
$probe=@'
set -eu
marker=/target/.nuxt-layers-desktop
if test -e "$marker" || test -L "$marker"; then
    if test ! -L "$marker" && test -f "$marker" && test "$(cat "$marker")" = nuxt-layers-desktop-v1; then
        echo "Coolify daemon state: marked Desktop installation."
    else
        echo "Refusing Coolify daemon state: invalid ownership marker." >&2
        exit 1
    fi
else
    ls -A /target >/dev/null
    for entry in /target/* /target/.[!.]* /target/..?*; do
        if test ! -e "$entry" && test ! -L "$entry"; then continue; fi
        case "$entry" in
            /target/applications|/target/backups|/target/databases|/target/images|/target/services|/target/ssh)
                if test -L "$entry" || test ! -d "$entry"; then
                    echo "Refusing Coolify daemon state: unexpected entry type: $entry" >&2
                    exit 1
                fi
                contents=$(ls -A "$entry")
                if test -n "$contents"; then
                    echo "Refusing Coolify daemon state: unmarked non-empty directory: $entry" >&2
                    exit 1
                fi
                ;;
            *)
                echo "Refusing Coolify daemon state: unexpected unmarked entry: $entry" >&2
                exit 1
                ;;
        esac
    done
    echo "Coolify daemon state: empty known bind-directory scaffold."
fi
'@
$probe=$probe.Replace("`r`n","`n").Replace("`r","`n")
if (-not $persistentManagement) {
    docker run --rm --pull never --network none --read-only --cap-drop ALL --cap-add DAC_OVERRIDE --user 0:0 --mount 'type=bind,src=/data/coolify,dst=/target,readonly' --entrypoint sh $image -ec $probe
} else { Write-Host 'Named management volumes selected; preserved legacy daemon-path copy excluded.' }
Write-Host "Planned removal: $($tasks.Count) legacy tasks, $($containers.Count) containers, $($volumes.Count) project volumes, $($networks.Count) project networks, $($paths.Count) protected local state directories, plus legacy Coolify daemon directory contents only for the legacy layout."
Write-Host 'Independent backup directories, dependency cache, images, other projects, native Debian and Windows security settings are excluded.'
if (-not $PSCmdlet.ShouldProcess('Disposable Nuxt Layers Docker Desktop installation','Permanently remove project resources, generated credentials and verified Coolify data')) { return }
# Destruction requires a reviewed replacement candidate; WhatIf remains a preview.
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
Assert-PreparedSecurityReview -PlanPath $PreparedPlan -AssessmentPath $SecurityAssessment -AcceptSecurityReview:$AcceptSecurityReview
# Do not allow task execution during destruction.
foreach ($task in $tasks) {
    $current=Get-ScheduledTask -TaskPath '\' -TaskName $task.TaskName
    if ($current.State -eq 'Running') { throw 'A maintenance task started during preflight. Retry after completion.' }
    Unregister-ScheduledTask -TaskPath '\' -TaskName $task.TaskName -Confirm:$false
}
foreach ($id in $containers) { docker rm -f $id | Out-Null }
foreach ($volume in $volumes) { docker volume rm $volume | Out-Null }
foreach ($network in $networks) { docker network rm $network | Out-Null }
# Only the verified daemon directory is mounted. Never mount the daemon root.
$purge=$probe+"`n"+'find /target -mindepth 1 -maxdepth 1 -exec rm -rf -- {} +; remaining=$(ls -A /target); test -z "$remaining"'
if (-not $persistentManagement) { docker run --rm --pull never --network none --read-only --cap-drop ALL --cap-add DAC_OVERRIDE --user 0:0 --mount 'type=bind,src=/data/coolify,dst=/target' --entrypoint sh $image -ec $purge }
foreach ($p in $paths) { Remove-Item -LiteralPath $p.FullName -Recurse -Force }
Write-Host 'Disposable Desktop installation retired. Independent backups and any preserved migration source remain excluded.'
