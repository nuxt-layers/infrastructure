#!/bin/sh
# Runs inside the installed Desktop pgBackRest image with ephemeral tmpfs only.
# Bootstrap an independent cluster, exercise the shipped scheduler, restore
# the newly scheduled backup and assert the synthetic row survived.
set -eu
umask 077
export DESKTOP_BACKUP_SCHEDULER=1 PGBACKREST_PG1_USER=acceptance
export PGDATA=/var/lib/postgresql/18/docker
marker=/backup/.nuxt-layers-full-backup.epoch
status=/backup/.nuxt-layers-maintenance.json
pid=
cleanup() {
    if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
    pg_ctl -D "$PGDATA" -m fast -w stop >/dev/null 2>&1 || true
}
trap cleanup EXIT
initdb -D "$PGDATA" --no-locale --encoding=UTF8 -A trust -U acceptance >/dev/null
cat >>"$PGDATA/postgresql.conf" <<'CONF'
listen_addresses = '127.0.0.1'
archive_mode = on
archive_command = 'pgbackrest-local archive-push %p'
archive_timeout = 60s
CONF
pg_ctl -D "$PGDATA" -w -l /tmp/postgres.log start >/dev/null
backrest stanza-create >/dev/null
backrest check >/dev/null
backrest --type=full backup >/dev/null
test -s "$marker"
labels() {
    backrest --output=json info | grep -o '"label":"[^"]*"' | sort
}
labels >/tmp/before.labels
test -s /tmp/before.labels
cycle() {
    rm -f "$status"
    /usr/local/bin/schedule &
    pid=$!
    i=0
    while [ "$i" -lt 180 ]; do
        if [ -f "$status" ] && grep -Fq "\"state\":\"$1\"" "$status"; then
            kill "$pid" 2>/dev/null || true
            wait "$pid" 2>/dev/null || true
            pid=
            return 0
        fi
        if [ -f "$status" ] && grep -Fq '"state":"failed"' "$status"; then return 1; fi
        kill -0 "$pid" 2>/dev/null || return 1
        i=$((i+1))
        sleep 1
    done
    return 1
}
cycle previous-backup-not-restore-verified
labels >/tmp/unchanged.labels
cmp /tmp/before.labels /tmp/unchanged.labels
psql -X -v ON_ERROR_STOP=1 -U acceptance -d postgres -c "CREATE TABLE maintenance_fixture(value text NOT NULL); INSERT INTO maintenance_fixture VALUES ('scheduled-backup-evidence');" >/dev/null
# Age only the disposable fixture's marker; never alter production timestamps.
printf '%s\n' "$(( $(date +%s)-86401 ))" >"$marker"
cycle backup-completed-not-restore-verified
labels >/tmp/after.labels
test "$(wc -l </tmp/after.labels)" -eq 2
if cmp -s /tmp/before.labels /tmp/after.labels; then exit 1; fi
test "$(cat "$marker")" -ge "$(( $(date +%s)-180 ))"
backrest check >/dev/null
pg_ctl -D "$PGDATA" -m fast -w stop >/dev/null
mv "$PGDATA" "$PGDATA.before-restore"
mkdir -m 700 "$PGDATA"
backrest --type=immediate --target-action=promote restore >/dev/null
cat >>"$PGDATA/postgresql.auto.conf" <<'CONF'
archive_mode = off
restore_command = 'backrest archive-get %f %p'
CONF
pg_ctl -D "$PGDATA" -w -l /tmp/restored.log start >/dev/null
i=0
while [ "$i" -lt 90 ]; do
    if [ "$(psql -X -At -U acceptance -d postgres -c 'SELECT NOT pg_is_in_recovery()' 2>/dev/null || true)" = t ]; then
        test "$(psql -X -At -v ON_ERROR_STOP=1 -U acceptance -d postgres -c 'SELECT value FROM maintenance_fixture')" = scheduled-backup-evidence
        echo 'PASS: isolated pgBackRest scheduled full backup, duplicate suppression and logical restore.'
        exit 0
    fi
    i=$((i+1))
    sleep 1
done
echo 'Isolated recovery did not reach consistency.' >&2
exit 1
