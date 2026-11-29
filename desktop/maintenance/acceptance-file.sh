#!/bin/sh
# Disposable restic repository and synthetic source; no live data or credentials.
set -eu
umask 077
export HOME=/tmp RESTIC_CACHE_DIR=/tmp/restic-cache
tr -d '\r' </fixture/loop.sh >/tmp/loop.sh
od -An -N32 -tx1 /dev/urandom | tr -d ' \n' >/run/backup-password
printf 'maintenance fixture\n' >/source/fixture.txt
r() { restic --password-file /run/backup-password -r /backup "$@"; }
r init >/dev/null
pid=
cleanup() { if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi; }
trap cleanup EXIT
cycle() {
    rm -f /state/status.json
    sh /tmp/loop.sh &
    pid=$!
    i=0
    while [ "$i" -lt 60 ]; do
        if [ -f /state/status.json ] && grep -Fq "\"state\":\"$1\"" /state/status.json; then
            cleanup; pid=
            return 0
        fi
        kill -0 "$pid" 2>/dev/null || return 1
        i=$((i+1))
        sleep 1
    done
    return 1
}
cycle backup-completed-not-restore-verified
test -s /state/last-success.epoch
r check >/dev/null
r restore latest --target /tmp/restored >/dev/null
cmp /source/fixture.txt /tmp/restored/source/fixture.txt
r snapshots --json >/tmp/before.json
cycle previous-backup-not-restore-verified
r snapshots --json >/tmp/after.json
cmp /tmp/before.json /tmp/after.json
# Advance only the disposable fixture's last-success marker, never the clock.
printf '%s\n' "$(( $(date +%s)-86401 ))" >/state/last-success.epoch
printf 'scheduled second backup\n' >/source/fixture.txt
cycle backup-completed-not-restore-verified
r check >/dev/null
r restore latest --target /tmp/restored-second >/dev/null
cmp /source/fixture.txt /tmp/restored-second/source/fixture.txt
printf '%s\n' invalid >/state/last-success.epoch
if sh /tmp/loop.sh; then echo 'Invalid fixture marker accepted.' >&2; exit 1; fi
grep -Fq '"state":"invalid-success-marker"' /state/status.json
echo 'PASS: isolated restic scheduling, duplicate suppression, integrity, restore and invalid-marker refusal.'
