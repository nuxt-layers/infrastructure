#!/bin/sh
# All paths are disposable tmpfs; no daemon socket or live data.
set -eu
migration=/tmp/migration.sh
mkdir -p /legacy/ssh/keys /legacy/ssh/mux /legacy/applications /legacy/databases /legacy/services /legacy/backups /legacy/images
test "$(sh "$migration" --classify-only)" = empty-scaffold
refuse() {
    if sh "$migration" --classify-only >/dev/null 2>&1; then
        echo 'Unexpected legacy source accepted.' >&2
        exit 1
    fi
    if sh "$migration" >/dev/null 2>&1; then
        echo 'Invalid source migrated.' >&2
        exit 1
    fi
    test -z "$(ls -A /desktop-data)"
    test -z "$(ls -A /backup-data)"
}
touch /legacy/applications/.foreign
refuse
rm /legacy/applications/.foreign
mkdir /legacy/foreign
refuse
rmdir /legacy/foreign
ln -s /not-present /legacy/ssh/keys/dangling
refuse
rm /legacy/ssh/keys/dangling
printf invalid >/legacy/.nuxt-layers-desktop
refuse
rm /legacy/.nuxt-layers-desktop
sh "$migration"
test ! -e /legacy/.nuxt-layers-desktop
test "$(cat /desktop-data/.nuxt-layers-persistent-v1)" = nuxt-layers-desktop-persistent-v1
test "$(cat /backup-data/.nuxt-layers-persistent-v1)" = nuxt-layers-desktop-persistent-v1
sh "$migration"
# Reset only the disposable destination fixture files, not the source.
find /desktop-data /backup-data -mindepth 1 -maxdepth 1 -exec rm -rf {} +
printf '%s\n' nuxt-layers-desktop-v1 >/legacy/.nuxt-layers-desktop
printf 'synthetic key\n' >/legacy/ssh/keys/fixture
printf 'synthetic backup\n' >/legacy/backups/fixture
test "$(sh "$migration" --classify-only)" = marked
sh "$migration"
cmp /legacy/ssh/keys/fixture /desktop-data/ssh/keys/fixture
cmp /legacy/backups/fixture /backup-data/fixture
test "$(cat /legacy/.nuxt-layers-desktop)" = nuxt-layers-desktop-v1
sh "$migration"
cmp /legacy/ssh/keys/fixture /desktop-data/ssh/keys/fixture
echo 'PASS: isolated migration accepted only empty known scaffold or valid marked source, preserved legacy files and refused foreign data.'
