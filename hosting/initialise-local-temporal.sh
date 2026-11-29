#!/usr/bin/env bash
set -euo pipefail
umask 077
[[ $EUID == 0 && $# == 1 ]] || { echo "Usage: sudo bash $0 <Coolify Compose project name>"; exit 2; }
project=$1
[[ $project =~ ^[a-z0-9][a-z0-9_-]*$ ]] || exit 2
root=$(cd "$(dirname "$0")/.." && pwd)
dir=/etc/nuxt-infrastructure/local-backend
systemctl is-active --quiet nuxt-ingress.service
nft list table inet nuxt_ingress >/dev/null
bash "$root/hosting/verify-docker-local.sh"
find_service() {
  local ids
  ids=$(docker ps -q --filter "label=com.docker.compose.project=$project" --filter "label=com.docker.compose.service=$1")
  [[ -n $ids && $ids != *$'\n'* ]] || { echo "Expected exactly one running $1 container" >&2; return 2; }
  printf '%s\n' "$ids"
}
db=$(find_service postgres-temporal)
server=$(find_service temporal)
[[ $(docker inspect --format '{{.Config.Image}}' "$server") == 'temporalio/auto-setup:1.27.2@sha256:b44cbfeb43dbeae42db113b44fb8414c3452f05643b3d6b1592f955277d73526' ]] || { echo 'Unexpected Temporal image'; exit 2; }
[[ $(docker inspect --format '{{.State.Health.Status}}' "$db") == healthy ]] || { echo 'Database not healthy'; exit 3; }
[[ -d $dir/state && -f $dir/coolify.env ]] || exit 2
exec 9>"$dir/initialise.lock"
flock -n 9 || { echo 'Initialisation already running'; exit 3; }
sql() {
  docker exec "$db" psql -X -At -v ON_ERROR_STOP=1 -U temporal_bootstrap -d "$1" -c "$2"
}
migration=$(sql postgres "SELECT rolcanlogin FROM pg_roles WHERE rolname='temporal_migration'")
execution=$(sql temporal "SELECT to_regclass('public.schema_version') IS NOT NULL")
visibility=$(sql temporal_visibility "SELECT to_regclass('public.schema_version') IS NOT NULL")
if [[ $migration == t && $execution == f && $visibility == f && ! -e $dir/state/temporal-ready ]]; then
  for target in temporal temporal_visibility; do
    schema=temporal
    [[ $target != temporal_visibility ]] || schema=visibility
    docker exec "$db" printenv H1_MIGRATION | docker exec -i "$server" bash -ec '
      IFS= read -r SQL_PASSWORD
      test -n "$SQL_PASSWORD"
      export SQL_PASSWORD
      temporal-sql-tool --plugin postgres12 --ep postgres-temporal -p 5432 -u temporal_migration --db "$1" setup-schema -v 0.0
      temporal-sql-tool --plugin postgres12 --ep postgres-temporal -p 5432 -u temporal_migration --db "$1" update-schema -d "/etc/temporal/schema/postgresql/v12/$2/versioned"
    ' bash "$target" "$schema"
  done
  docker exec -i "$db" psql -X -U temporal_bootstrap -d postgres -v ON_ERROR_STOP=1 <"$root/temporal/hardened/finalise.sql"
elif [[ $migration != f || $execution != t || $visibility != t ]]; then
  echo 'Unexpected or partially migrated state; preserve data and reconcile explicitly.'
  exit 3
fi
[[ $(sql temporal 'SELECT curr_version FROM schema_version') == 1.16 ]]
[[ $(sql temporal_visibility 'SELECT curr_version FROM schema_version') == 1.9 ]]
[[ $(sql postgres "SELECT NOT rolcanlogin FROM pg_roles WHERE rolname='temporal_migration'") == t ]]
[[ $(sql temporal "SELECT NOT has_table_privilege('temporal_execution','schema_version','UPDATE')") == t ]]
[[ $(sql temporal_visibility "SELECT NOT has_table_privilege('temporal_visibility_runtime','schema_version','UPDATE')") == t ]]
install -m 0444 /dev/null "$dir/state/temporal-ready"
echo 'PASS: expected schema versions and disabled migration role. Frontend startup released; namespace bootstrap and consumer readiness remain required.'
bash "$root/hosting/verify-docker-local.sh"
