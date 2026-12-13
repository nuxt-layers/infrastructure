#!/bin/sh
# Runs inside the already authorised management host; no new Docker socket
# consumer is introduced. Scope every daemon operation to the exact provider.
set -u
umask 077
root=/object-control
guard=$root/write.guard
intent=$root/restart-intent.json
child=nuxt-layers-desktop-object-snapshot
volume=nuxt-layers-development_object_data
publish() {
    jq -nc --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg state "$1" '{observedAt:$at,state:$state}' >"$root/status.json.next" &&
        mv -f "$root/status.json.next" "$root/status.json"
}
provider() {
    ids=$(docker ps -aq --no-trunc --filter label=com.docker.compose.project=nuxt-layers-development --filter label=com.docker.compose.service=seaweedfs) || return 1
    printf '%s' "$ids" | grep -Eq '^[a-f0-9]{64}$' || return 1
    docker inspect "$ids" | jq -e --arg volume "$volume" '
      length==1 and (.[0] as $c |
      ($c.Config.Labels["com.docker.compose.project"]=="nuxt-layers-development") and
      ($c.Config.Labels["com.docker.compose.service"]=="seaweedfs") and
      ($c.Config.Image|test("^chrislusf/seaweedfs:[a-zA-Z0-9._-]+@sha256:[a-f0-9]{64}$")) and
      ($c.HostConfig.RestartPolicy.Name=="unless-stopped") and
      ([$c.Mounts[]|select(.Destination=="/data" and .Type=="volume" and .Name==$volume and .RW)]|length==1))' >/dev/null || return 1
    printf '%s\n' "$ids"
}
release() {
    [ "$(cat "$guard/owner" 2>/dev/null)" = controller ] || return 1
    rm -f "$guard/owner" && rmdir "$guard"
}
recover() {
    [ -f "$intent" ] || return 0
    [ "$(cat "$guard/owner" 2>/dev/null)" = controller ] || return 1
    id=$(provider) || return 1
    saved=$(jq -er '.containerId' "$intent") || return 1
    image=$(jq -er '.image' "$intent") || return 1
    [ "$saved" = "$id" ] && [ "$image" = "$(docker inspect --format '{{.Config.Image}}' "$id")" ] || return 1
    # The child can outlive an interrupted controller. Stop only the
    # uniquely named, labelled snapshot belonging to this exact intent.
    ids=$(docker ps -aq --no-trunc --filter "name=^/$child$") || return 1
    if [ -n "$ids" ]; then
        printf '%s' "$ids" | grep -Eq '^[a-f0-9]{64}$' || return 1
        docker inspect "$ids" | jq -e --arg id "$id" --arg volume "$volume" '
          .[0] as $c | $c.Config.Labels["nuxt-layers.scope"]=="desktop-object-snapshot" and
          $c.Config.Labels["nuxt-layers.object-provider"]==$id and
          ([$c.Mounts[]|select(.Destination=="/objects" and .Name==$volume and (.RW|not))]|length==1)' >/dev/null || return 1
        if [ "$(docker inspect --format '{{.State.Running}}' "$ids")" = true ]; then
            docker stop --time 90 "$ids" >/dev/null || return 1
        fi
        # --rm usually removes it automatically. Never remove an unrelated name.
        if docker inspect "$ids" >/dev/null 2>&1; then docker rm "$ids" >/dev/null || return 1; fi
    fi
    # No other consumer may still hold the cold volume during restart.
    others=$(docker ps -q --filter "volume=$volume") || return 1
    running=$(docker inspect --format '{{.State.Running}}' "$id") || return 1
    if [ "$running" = true ]; then
        [ "$others" = "$(printf '%s' "$id" | cut -c1-12)" ] || return 1
    else
        [ -z "$others" ] || return 1
        docker start "$id" >/dev/null || return 1
    fi
    [ "$(docker inspect --format '{{.State.Running}}' "$id")" = true ] || return 1
    stage=$(jq -er '.stage' "$intent") || return 1
    case "$stage" in stage-[a-zA-Z0-9]*) ;; *) return 1;; esac
    printf '%s' "$stage" | grep -Eq '^stage-[a-zA-Z0-9]+$' || return 1
    [ ! -L "$root/$stage" ] || return 1
    rm -rf "$root/$stage" || return 1
    rm -f "$intent" || return 1
    release
}
retain() {
    days=$(jq -er '.retentionDays // 0' "$root/profile.json") || return 1
    [ "$days" = 0 ] && return 0
    minimum=$(jq -er '.retentionMinimum' "$root/profile.json") || return 1
    case "$days" in ''|*[!0-9]*) return 1;; esac
    case "$minimum" in ''|*[!0-9]*) return 1;; esac
    [ "$days" -ge 1 ] && [ "$days" -le 3650 ] && [ "$minimum" -ge 2 ] && [ "$minimum" -le 100 ] || return 1
    # The provider is running again. Reclaim only unreferenced repository data.
    docker run --rm --pull never --network none --read-only --cap-drop ALL --security-opt no-new-privileges --tmpfs /tmp --memory 768m --cpus 1 --pids-limit 128 -e HOME=/tmp -e RESTIC_CACHE_DIR=/tmp/cache \
      --mount "type=bind,src=$repo,dst=/backup" --mount "type=bind,src=$password,dst=/run/backup-password,readonly" \
      --entrypoint sh "$restic" -ec '[ ! -e /backup/.nuxt-layers-retention-hold ] || exit 0; exec restic --password-file /run/backup-password -r /backup forget --tag desktop-seaweedfs-v1 --group-by paths --keep-within "$1"d --keep-last "$2" --keep-tag protected --prune' sh "$days" "$minimum"
}
snapshot() {
    id=$(provider) || return 1
    [ "$(docker inspect --format '{{.State.Running}}' "$id")" = true ] || return 1
    image=$(docker inspect --format '{{.Config.Image}}' "$id") || return 1
    # Preflight the independent encrypted repository before downtime.
    docker run --rm --pull never --network none --read-only --cap-drop ALL --security-opt no-new-privileges --tmpfs /tmp --memory 768m --cpus 1 --pids-limit 128 -e HOME=/tmp -e RESTIC_CACHE_DIR=/tmp/cache \
      --mount "type=bind,src=$repo,dst=/backup,readonly" --mount "type=bind,src=$password,dst=/run/backup-password,readonly" \
      "$restic" --password-file /run/backup-password -r /backup --no-lock snapshots --latest 1 >/dev/null 2>&1 || return 1
    mkdir "$guard" || return 2
    printf controller >"$guard/owner" || return 1
    # Host credential provisioning shares the guard. Recheck exact identity
    # after acquisition before taking a snapshot or stopping the provider.
    if [ "$(provider)" != "$id" ] || [ "$(docker inspect --format '{{.State.Running}}' "$id")" != true ]; then release; return 1; fi
    stagePath=$(mktemp -d "$root/stage-XXXXXXXX") || { release; return 1; }
    stage=$(basename "$stagePath")
    # Copy the provider's actual mounted configuration, not a possibly
    # newer desired configuration on the host.
    if ! docker cp "$id:/run/config/s3.json" "$stagePath/s3.json" >/dev/null 2>&1 ||
       ! jq -nc --arg image "$image" --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{image:$image,format:"seaweedfs-cold-v1",capturedAt:$at}' >"$stagePath/manifest.json"; then
        rm -rf "$stagePath"; release; return 1
    fi
    if ! jq -nc --arg id "$id" --arg image "$image" --arg stage "$stage" '{containerId:$id,image:$image,stage:$stage}' >"$intent.next" ||
       ! mv -f "$intent.next" "$intent"; then
        rm -rf "$stagePath"; release; return 1
    fi
    publish backup-running
    ok=0
    if docker stop --time 90 "$id" >/dev/null &&
       docker inspect "$id" | jq -e '.[0].State | (.Running|not) and (.OOMKilled|not) and .ExitCode==0' >/dev/null &&
       others=$(docker ps -q --filter "volume=$volume") && [ -z "$others" ]; then
        # Use the daemon-visible path of this management host's protected
        # object-control bind, discovered from the actual container.
        if docker run --rm --pull never --name "$child" --label nuxt-layers.scope=desktop-object-snapshot --label "nuxt-layers.object-provider=$id" \
          --network none --read-only --cap-drop ALL --security-opt no-new-privileges --tmpfs /tmp --memory 768m --cpus 1 --pids-limit 128 -e HOME=/tmp -e RESTIC_CACHE_DIR=/tmp/cache \
          --mount "type=bind,src=$repo,dst=/backup" --mount "type=bind,src=$password,dst=/run/backup-password,readonly" \
          --cap-add DAC_READ_SEARCH --mount "type=volume,src=$volume,dst=/objects,readonly" --mount "type=bind,src=$controlSource/$stage,dst=/metadata,readonly" \
          "$restic" --password-file /run/backup-password -r /backup backup --tag desktop-seaweedfs-v1 /objects /metadata >/dev/null 2>&1; then ok=1; fi
    fi
    if ! recover; then publish restart-recovery-required; return 1; fi
    if [ "$ok" = 1 ]; then
        date +%s >"$root/last-success.epoch.next" && mv -f "$root/last-success.epoch.next" "$root/last-success.epoch" || return 1
        if retain >/dev/null 2>&1; then
            rm -f "$root/retention-failed"
            publish backup-completed-not-restore-verified
            return 0
        fi
        touch "$root/retention-failed"
        return 1
    fi
    return 1
}
cycle() {
    if [ -f "$intent" ]; then
        if recover; then publish interrupted-backup-recovered; else publish restart-recovery-required; fi
        return
    fi
    if [ -d "$guard" ]; then
        # A controller killed before writing its intent did not stop the
        # provider. It is safe to release its own abandoned guard on restart
        # only when no owned backup child exists and the provider is running.
        if [ "$(cat "$guard/owner" 2>/dev/null)" = controller ]; then
            id=$(provider) || { publish restart-recovery-required; return; }
            [ "$(docker inspect --format '{{.State.Running}}' "$id")" = true ] &&
              [ -z "$(docker ps -aq --filter "name=^/$child$")" ] && release || { publish restart-recovery-required; return; }
        else
            publish writer-busy-or-interrupted; return
        fi
    fi
    if [ ! -f "$root/profile.json" ]; then publish not-configured; return; fi
    repo=$(jq -er '.repository' "$root/profile.json") || { publish configuration-invalid; return; }
    password=$(jq -er '.password' "$root/profile.json") || { publish configuration-invalid; return; }
    restic=$(jq -er '.resticImage' "$root/profile.json") || { publish configuration-invalid; return; }
    hour=$(jq -er '.hour' "$root/profile.json") || { publish configuration-invalid; return; }
    timezone=$(jq -er '.timeZone' "$root/profile.json") || { publish configuration-invalid; return; }
    { printf '%s' "$restic" | grep -Eq '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$' ||
      { printf '%s' "$restic" | grep -Eq '^sha256:[a-f0-9]{64}$' &&
        [ "$(docker image inspect --format '{{index .Config.Labels "org.nuxt-layers.desktop.provider"}}' "$restic")" = RESTIC_IMAGE ]; }; } &&
      printf '%s' "$hour" | grep -Eq '^([0-9]|1[0-9]|2[0-3])$' &&
      printf '%s' "$timezone" | grep -Eq '^[a-zA-Z0-9_+/-]+$' &&
      [ -f "/usr/share/zoneinfo/$timezone" ] || { publish configuration-invalid; return; }
    for p in "$repo" "$password"; do
        printf '%s' "$p" | grep -Eq '^/(run/desktop/mnt/host|host_mnt)/[a-zA-Z]/[^,"]+$' || { publish configuration-invalid; return; }
    done
    host=$(docker ps -q --no-trunc --filter label=com.docker.compose.project=nuxt-layers-management --filter label=com.docker.compose.service=management-host) || { publish failed; return; }
    printf '%s' "$host" | grep -Eq '^[a-f0-9]{64}$' || { publish failed; return; }
    controlSource=$(docker inspect "$host" | jq -er '.[0].Mounts[] | select(.Destination=="/object-control" and .Type=="bind" and .RW) | .Source') || { publish failed; return; }
    printf '%s' "$controlSource" | grep -Eq '^/(run/desktop/mnt/host|host_mnt)/[a-zA-Z]/[^,"]+$' || { publish configuration-invalid; return; }
    now=$(date +%s)
    last=0
    if [ -f "$root/last-success.epoch" ]; then last=$(cat "$root/last-success.epoch"); fi
    case "$last" in ''|*[!0-9]*) publish invalid-success-marker; return;; esac
    if [ "$last" -gt "$now" ]; then publish clock-invalid; return; fi
    if [ "$((now-last))" -lt 86400 ]; then
        if [ -f "$root/retention-failed" ]; then publish failed; else publish previous-backup-not-restore-verified; fi
        return
    fi
    localHour=$(TZ="$timezone" date +%H | sed 's/^0//')
    if [ "$localHour" != "$hour" ]; then publish waiting-for-approved-window; return; fi
    snapshot
    code=$?
    if [ "$code" = 2 ]; then publish writer-busy-or-interrupted
    elif [ "$code" != 0 ] && [ ! -f "$intent" ]; then publish failed
    elif [ "$code" != 0 ]; then publish restart-recovery-required
    fi
}
# A single process is started by the management container entrypoint.
# A daemon shutdown may interrupt the current child; the durable intent
# is always reconciled before any new backup on the next start.
if [ "${1:-}" != --source-only ]; then
    while :; do
        cycle
        sleep 60
    done
fi
