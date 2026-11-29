#!/bin/sh
set -eu
umask 077
root=/desktop-data
backup=/backup-data
marker="$root/.nuxt-layers-persistent-v1"
if [ ! -f "$marker" ]; then
    test -z "$(ls -A "$root")" && test -z "$(ls -A "$backup")" || { echo 'Partial or foreign persistent management volume; reconcile explicitly.' >&2; exit 1; }
    if [ -d /legacy ]; then
        test -f /legacy/.nuxt-layers-desktop
        test "$(cat /legacy/.nuxt-layers-desktop)" = nuxt-layers-desktop-v1
        test -z "$(find /legacy -type l -print -quit)" || { echo 'Legacy symlink requires explicit reconciliation.' >&2; exit 1; }
        for item in /legacy/* /legacy/.[!.]* /legacy/..?*; do
            [ -e "$item" ] || continue
            [ "$item" != /legacy/backups ] || continue
            cp -a "$item" "$root/"
        done
        if [ -d /legacy/backups ]; then cp -a /legacy/backups/. "$backup/"; fi
    fi
    for name in ssh applications databases services images proxy proxy/dynamic sentinel ssh/keys ssh/mux backups metrics image-scans; do
        mkdir -p "$root/$name"
        chown 9999:0 "$root/$name"
        chmod 700 "$root/$name"
    done
    chown 9999:0 "$root" "$backup"
    chmod 700 "$root" "$backup"
    mkdir -p "$root/nuxt-layers-probe"
    chmod 755 "$root/nuxt-layers-probe"
    printf '%s\n' nuxt-layers-desktop-bind-probe-v1 >"$root/nuxt-layers-probe/index.html"
    chmod 644 "$root/nuxt-layers-probe/index.html"
    printf '%s\n' nuxt-layers-desktop-persistent-v1 >"$backup/.nuxt-layers-persistent-v1"
    printf '%s\n' nuxt-layers-desktop-persistent-v1 >"$marker"
fi
test "$(cat "$marker")" = nuxt-layers-desktop-persistent-v1
test "$(cat "$backup/.nuxt-layers-persistent-v1")" = nuxt-layers-desktop-persistent-v1
test "$(cat "$root/nuxt-layers-probe/index.html")" = nuxt-layers-desktop-bind-probe-v1
