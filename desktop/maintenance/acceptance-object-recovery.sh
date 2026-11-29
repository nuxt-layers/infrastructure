#!/bin/sh
# Run inside the management image with network none, no Docker socket and
# temporary state. The daemon seam is simulated; no live provider is touched.
set -eu
set -- --source-only
. /usr/local/bin/object-maintenance.sh
set --
id=$(printf '%064d' 1)
childId=$(printf '%064d' 2)
image="chrislusf/seaweedfs:fixture@sha256:$(printf '%064d' 3)"
provider() { printf '%s\n' "$id"; }
docker() {
    case "$1" in
      ps)
        case "$*" in
          *"name=^/$child$"*) if [ -f /tmp/child ]; then printf '%s\n' "$childId"; fi;;
          *"volume=$volume"*) if [ -f /tmp/foreign-volume ]; then printf 'foreign\n'; elif [ -f /tmp/running ]; then printf '%s\n' "$id" | cut -c1-12; fi;;
          *) return 1;;
        esac;;
      inspect)
        if [ "$2" = --format ]; then
            case "$3" in
              '{{.Config.Image}}') printf '%s\n' "$image";;
              '{{.State.Running}}')
                if [ "$4" = "$childId" ]; then if [ -f /tmp/child-running ]; then echo true; else echo false; fi
                elif [ "$4" = "$id" ]; then if [ -f /tmp/running ]; then echo true; else echo false; fi
                else return 1; fi;;
              *) return 1;;
            esac
        elif [ "$2" = "$childId" ] && [ -f /tmp/child ]; then
            scope=desktop-object-snapshot
            if [ -f /tmp/foreign-child ]; then scope=foreign; fi
            jq -nc --arg scope "$scope" --arg id "$id" --arg volume "$volume" '[{Config:{Labels:{"nuxt-layers.scope":$scope,"nuxt-layers.object-provider":$id}},Mounts:[{Destination:"/objects",Name:$volume,RW:false}]}]'
        else return 1; fi;;
      stop)
        [ "$4" = "$childId" ] || return 1
        rm -f /tmp/child-running
        echo stop-child >>/tmp/actions;;
      rm)
        [ "$2" = "$childId" ] || return 1
        rm -f /tmp/child
        echo remove-child >>/tmp/actions;;
      start)
        [ "$2" = "$id" ] || return 1
        touch /tmp/running
        echo start-provider >>/tmp/actions;;
      *) return 1;;
    esac
}
mkdir -p "$guard" "$root/stage-fixture"
printf controller >"$guard/owner"
write_intent() {
    jq -nc --arg id "$1" --arg image "$image" '{containerId:$id,image:$image,stage:"stage-fixture"}' >"$intent"
}
write_intent "$(printf '%064d' 9)"
if recover; then echo 'Mismatched provider intent accepted.' >&2; exit 1; fi
test ! -e /tmp/actions
write_intent "$id"
touch /tmp/child /tmp/child-running /tmp/foreign-child
if recover; then echo 'Foreign child accepted.' >&2; exit 1; fi
test ! -e /tmp/actions
rm /tmp/foreign-child
touch /tmp/foreign-volume
if recover; then echo 'Foreign volume consumer accepted.' >&2; exit 1; fi
test ! -e /tmp/running
test -f "$intent"
rm /tmp/foreign-volume
recover
test -f /tmp/running
test ! -e "$intent"
test ! -e "$guard"
test ! -e "$root/stage-fixture"
test "$(cat /tmp/actions)" = "$(printf 'stop-child\nremove-child\nstart-provider')"
recover
test "$(grep -c start-provider /tmp/actions)" -eq 1
echo 'PASS: isolated object restart-intent state machine refused mismatched identity and foreign resources, then recovered once.'
