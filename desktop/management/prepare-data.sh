#!/bin/sh
set -eu
umask 077
root=/desktop-data
marker="$root/.nuxt-layers-desktop"
if [ ! -f "$marker" ]; then
    test -z "$(ls -A "$root")" || { echo 'Existing unmanaged daemon data path; refusing adoption.' >&2; exit 1; }
    printf '%s\n' nuxt-layers-desktop-v1 > "$marker"
fi
test "$(cat "$marker")" = nuxt-layers-desktop-v1
chown 9999:0 "$root"
chmod 700 "$root"
for name in ssh applications databases services backups images proxy proxy/dynamic sentinel ssh/keys ssh/mux; do
    mkdir -p "$root/$name"
    chown 9999:0 "$root/$name"
    chmod 700 "$root/$name"
done
mkdir -p "$root/nuxt-layers-probe"
# The probe contains no secrets; nginx may read only this specific subtree.
chmod 755 "$root/nuxt-layers-probe"
printf '%s\n' 'nuxt-layers-desktop-bind-probe-v1' > "$root/nuxt-layers-probe/index.html"
chmod 644 "$root/nuxt-layers-probe/index.html"
