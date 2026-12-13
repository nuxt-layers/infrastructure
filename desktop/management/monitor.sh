#!/bin/sh
# Redacted operational observations from the existing control-plane authority.
set -u
umask 077
state=/monitor/status.json
observation() {
    file=$1
    max=$2
    if [ ! -f "$file" ]; then printf unknown; return; fi
    at=$(jq -er '.observedAt' "$file" 2>/dev/null) || { printf unknown; return; }
    epoch=$(date -u -d "$at" +%s 2>/dev/null) || { printf unknown; return; }
    now=$(date +%s)
    if [ "$epoch" -gt "$((now+60))" ] || [ "$epoch" -lt "$((now-max))" ]; then printf stale; return; fi
    value=$(jq -er '.state' "$file" 2>/dev/null) || { printf unknown; return; }
    case "$value" in
      observed|desired-written-not-protocol-verified|backup-completed-not-restore-verified|previous-backup-not-restore-verified|backup-running|waiting-for-database|waiting-for-initial-operator-backup|waiting-for-approved-window|interrupted-backup-recovered|restart-recovery-required|writer-busy-or-interrupted|not-configured|configuration-invalid|invalid-success-marker|clock-invalid|failed|degraded) printf '%s' "$value";;
      *) printf unknown;;
    esac
}
observe_container() {
    project=$1; service=$2
    ids=$(docker ps -aq --filter "label=com.docker.compose.project=$project" --filter "label=com.docker.compose.service=$service" 2>/dev/null) || { printf unknown; return; }
    if [ -z "$ids" ]; then printf missing; return; fi
    printf '%s' "$ids" | grep -Eq '^[a-f0-9]{12,64}$' || { printf unknown; return; }
    docker inspect --format '{{json .State}}' "$ids" 2>/dev/null | jq -er 'if .Running!=true then "unavailable" elif .Health.Status=="unhealthy" then "degraded" elif .Health.Status=="healthy" then "container-healthy" else "running-unverified" end' || printf unknown
}
database() {
    service=$1
    ids=$(docker ps -q --filter label=com.docker.compose.project=nuxt-layers-development --filter "label=com.docker.compose.service=$service" 2>/dev/null) || { printf unknown; return; }
    printf '%s' "$ids" | grep -Eq '^[a-f0-9]{12,64}$' || { printf unknown; return; }
    tmp=$(mktemp /monitor/.database-XXXXXXXX) || { printf unknown; return; }
    if docker exec -u postgres "$ids" cat /backup/.nuxt-layers-maintenance.json >"$tmp" 2>/dev/null; then observation "$tmp" 2100; else printf unknown; fi
    rm -f "$tmp"
}
cycle() {
    rows='[]'
    extra=''
    if jq -e '.administrationRequired == true' /operations-read/maintenance.json >/dev/null 2>&1; then
        extra='nuxt-layers-development:seaweed-s3 nuxt-layers-development:mailpit-smtp nuxt-layers-support:pgadmin nuxt-layers-support:valkey-admin nuxt-layers-support:seaweed-admin nuxt-layers-support:application-relay nuxt-layers-support:temporal-relay nuxt-layers-support:control-relay nuxt-layers-support:temporal-ui nuxt-layers-support:temporal-ui-gateway nuxt-layers-support:temporal-frontend-relay'
    fi
    for group in \
      'nuxt-layers-development:postgres-app' 'nuxt-layers-development:postgres-temporal' 'nuxt-layers-development:temporal' 'nuxt-layers-development:seaweedfs' 'nuxt-layers-development:mailpit' 'nuxt-layers-development:jwks' \
      'nuxt-layers-management:coolify' 'nuxt-layers-management:postgres' 'nuxt-layers-management:redis' 'nuxt-layers-management:management-host' \
      'nuxt-layers-support:proxy' 'nuxt-layers-support:dns' 'nuxt-layers-support:site' \
      'nuxt-layers-maintenance:temporal-token-renewal' 'nuxt-layers-maintenance:ingress-renewal' $extra; do
        project=$(printf '%s' "$group" | cut -d: -f1); service=$(printf '%s' "$group" | cut -d: -f2)
        value=$(observe_container "$project" "$service")
        rows=$(printf '%s' "$rows" | jq -c --arg project "$project" --arg service "$service" --arg state "$value" '.+[{project:$project,service:$service,state:$state}]') || return 1
    done
    token=$(observation /operations-read/temporal-maintenance/status.json 1800)
    ingress=$(observation /operations-read/ingress-maintenance/status.json 2100)
    object=$(observation /object-control/status.json 300)
    app=$(database postgres-app)
    temporal=$(database postgres-temporal)
    files=not-configured
    if jq -e '.fileBackup != null' /operations-read/maintenance.json >/dev/null 2>&1; then
        files=$(observation /operations-read/file-maintenance/status.json 2100)
    elif [ ! -f /operations-read/maintenance.json ]; then files=unknown; fi
    management=unknown
    if [ "$(cat /data/coolify/.nuxt-layers-persistent-v1 2>/dev/null)" = nuxt-layers-desktop-persistent-v1 ] &&
       [ "$(cat /data/coolify/backups/.nuxt-layers-persistent-v1 2>/dev/null)" = nuxt-layers-desktop-persistent-v1 ]; then management=persistent-volume-present; fi
    jq -nc --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --argjson containers "$rows" --arg token "$token" --arg ingress "$ingress" --arg object "$object" --arg app "$app" --arg temporal "$temporal" --arg files "$files" --arg management "$management" '
      {observedAt:$at,containers:$containers,maintenance:{temporalTokens:$token,ingress:$ingress,objectBackup:$object,applicationBackup:$app,temporalBackup:$temporal,fileBackup:$files,managementStorage:$management}} |
      .outcome = (if any(.containers[]; .state=="missing" or .state=="unavailable" or .state=="degraded" or .state=="unknown") or
      any(.maintenance[]; .=="stale" or .=="failed" or .=="degraded" or .=="unknown" or .=="restart-recovery-required" or .=="configuration-invalid" or .=="invalid-success-marker" or .=="clock-invalid" or .=="writer-busy-or-interrupted")
      then "degraded" else "observed-not-full-readiness" end)' >"$state.next" && mv -f "$state.next" "$state"
}
if [ "${1:-}" != --source-only ]; then
while :; do
    if ! cycle; then
        jq -nc --arg at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{observedAt:$at,outcome:"degraded",containers:[],maintenance:{state:"unknown"}}' >"$state.next" && mv -f "$state.next" "$state"
    fi
    sleep 60
done
fi
