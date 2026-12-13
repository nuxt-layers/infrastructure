#!/bin/sh
# Docker-owned, network-disabled file backup scheduler.
# Only the approved source, independent repository, password file and
# dedicated status directory are mounted. No Docker API or host scheduler.
set -eu
umask 077
export RESTIC_CACHE_DIR=/tmp/restic-cache HOME=/tmp
status=/state/status.json
success=/state/last-success.epoch

publish() {
    printf '{"observedAt":"%s","state":"%s"}\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" > "$status.next"
    mv -f "$status.next" "$status"
}
retain() {
    [ -n "${DESKTOP_RETENTION_DAYS:-}" ] || return 0
    [ ! -e /backup/.nuxt-layers-retention-hold ] || return 0
    case "$DESKTOP_RETENTION_DAYS" in ''|*[!0-9]*) return 1;; esac
    case "${DESKTOP_RETENTION_MINIMUM:-}" in ''|*[!0-9]*) return 1;; esac
    [ "$DESKTOP_RETENTION_DAYS" -ge 1 ] && [ "$DESKTOP_RETENTION_DAYS" -le 3650 ] && [ "$DESKTOP_RETENTION_MINIMUM" -ge 2 ] && [ "$DESKTOP_RETENTION_MINIMUM" -le 100 ] || return 1
    restic --password-file /run/backup-password -r /backup forget --tag desktop-files-v1 --group-by paths --keep-within "${DESKTOP_RETENTION_DAYS}d" --keep-last "$DESKTOP_RETENTION_MINIMUM" --keep-tag protected --prune
}
stop=0
trap 'stop=1' TERM INT
while [ "$stop" -eq 0 ]; do
    now=$(date +%s)
    last=0
    if [ -f "$success" ]; then
        last=$(cat "$success")
        case "$last" in ''|*[!0-9]*) publish invalid-success-marker; exit 1;; esac
        if [ "$last" -gt "$now" ]; then publish clock-invalid; exit 1; fi
    fi
    if [ "$((now-last))" -ge 86400 ]; then
        publish backup-running
        if restic --password-file /run/backup-password -r /backup backup --tag desktop-files-v1 /source >/dev/null 2>&1; then
            date +%s > "$success.next"
            mv -f "$success.next" "$success"
            if retain >/dev/null 2>&1; then
                rm -f /state/retention-failed
                publish backup-completed-not-restore-verified
            else
                touch /state/retention-failed
                publish failed
            fi
        else
            publish failed
        fi
    elif [ -f /state/retention-failed ]; then
        publish failed
    else
        publish previous-backup-not-restore-verified
    fi
    [ "$stop" -eq 0 ] || break
    sleep 900 &
    wait "$!" || true
done
