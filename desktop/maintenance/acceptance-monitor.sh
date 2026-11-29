#!/bin/sh
set -eu
set -- --source-only
. /usr/local/bin/monitor.sh
set --
test "$(observation /tmp/not-present 300)" = unknown
jq -nc --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{observedAt:$at,state:"observed"}' >/tmp/fixture.json
test "$(observation /tmp/fixture.json 300)" = observed
jq -nc --arg at "$(date -u -d '10 minutes ago' +%Y-%m-%dT%H:%M:%SZ)" '{observedAt:$at,state:"observed"}' >/tmp/fixture.json
test "$(observation /tmp/fixture.json 300)" = stale
jq -nc --arg at "$(date -u -d '10 minutes' +%Y-%m-%dT%H:%M:%SZ)" '{observedAt:$at,state:"observed"}' >/tmp/fixture.json
test "$(observation /tmp/fixture.json 300)" = stale
jq -nc --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{observedAt:$at,state:"failed"}' >/tmp/fixture.json
test "$(observation /tmp/fixture.json 300)" = failed
printf '%s' invalid >/tmp/fixture.json
test "$(observation /tmp/fixture.json 300)" = unknown
echo 'PASS: isolated monitoring rejected stale, future, malformed and missing observations and preserved failure.'
