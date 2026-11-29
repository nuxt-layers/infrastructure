#!/bin/sh
set -eu
umask 077
root=/desktop-data
backup=/backup-data
marker="$root/.nuxt-layers-persistent-v1"
# A Desktop restart can recreate empty mount directories without retaining
# the original daemon-path marker. Accept only a precise empty scaffold,
# never unknown data, links or an invalid marker.
classify_legacy() {
    test -d /legacy && test ! -L /legacy || return 1
    legacyMarker=/legacy/.nuxt-layers-desktop
    if [ -e "$legacyMarker" ] || [ -L "$legacyMarker" ]; then
        test -f "$legacyMarker" && test ! -L "$legacyMarker" &&
          test "$(cat "$legacyMarker")" = nuxt-layers-desktop-v1 || return 1
        test -z "$(find /legacy -type l -print -quit)" || return 1
        printf '%s\n' marked
        return
    fi
    # Enumerate all entries including hidden names. No files or unknown
    # directories may be present, even below an expected directory.
    entries=$(find /legacy -mindepth 1 -print) || return 1
    # Reject names containing newlines (the only permitted names are fixed).
    invalid=$(find /legacy -mindepth 1 ! -type d -print -quit) || return 1
    test -z "$invalid" || return 1
    if [ -n "$entries" ]; then
        printf '%s\n' "$entries" | while IFS= read -r entry; do
            case "$entry" in
              /legacy/ssh|/legacy/ssh/keys|/legacy/ssh/mux|/legacy/applications|/legacy/databases|/legacy/services|/legacy/backups|/legacy/images) ;;
              *) exit 1;;
            esac
        done || return 1
    fi
    printf '%s\n' empty-scaffold
}
if [ "${1:-}" = --classify-only ]; then
    classify_legacy || { echo 'Unmarked legacy Coolify data is not a known empty scaffold; preserve and reconcile explicitly.' >&2; exit 1; }
    exit 0
fi
if [ ! -f "$marker" ]; then
    test -z "$(ls -A "$root")" && test -z "$(ls -A "$backup")" || { echo 'Partial or foreign persistent management volume; reconcile explicitly.' >&2; exit 1; }
    if [ -d /legacy ]; then
        legacyKind=$(classify_legacy) || { echo 'Legacy Coolify state is not a known empty scaffold or valid marked source.' >&2; exit 1; }
        if [ "$legacyKind" = marked ]; then
        for item in /legacy/* /legacy/.[!.]* /legacy/..?*; do
            [ -e "$item" ] || continue
            [ "$item" != /legacy/backups ] || continue
            cp -a "$item" "$root/"
        done
        if [ -d /legacy/backups ]; then cp -a /legacy/backups/. "$backup/"; fi
        fi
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
