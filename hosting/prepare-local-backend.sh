#!/usr/bin/env bash
set -euo pipefail
umask 077
if [[ $# == 0 ]]; then
  set -- chrislusf/seaweedfs:latest@sha256:7ca46aeae2f223b37e5d91593c17ab37738eec6df6ab69b48a0487f7643342b9 axllent/mailpit:latest@sha256:23a2ef85bc50853ab3093645d1d64679afd8887e89da5e48a88940c172591a4e
fi
[[ $EUID == 0 && $# == 2 ]] || { echo "Usage: sudo bash $0 <reviewed-seaweedfs-image@sha256:digest> <reviewed-mailpit-image@sha256:digest>"; exit 2; }
for image in "$@"; do
  [[ $image =~ ^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$ ]] || { echo 'Reviewed digest-qualified images required'; exit 2; }
done
root=$(cd "$(dirname "$0")/.." && pwd)
dir=/etc/nuxt-infrastructure/local-backend
systemctl is-active --quiet nuxt-ingress.service
nft list table inet nuxt_ingress >/dev/null
bash "$root/hosting/verify-docker-local.sh"
[[ ! -e $dir ]] || { echo 'Existing configuration retained; reconcile explicitly, never rotate on rerun.'; exit 3; }
command -v openssl >/dev/null
command -v python3 >/dev/null
install -d -m 0700 "$dir"
install -d -m 0755 "$dir/state" "$dir/dynamicconfig"
for name in app-password temporal-password; do
  openssl rand -hex 32 >"$dir/$name"
  chmod 0444 "$dir/$name"
done
install -m 0444 "$root/temporal/hardened/provision.sql" "$dir/provision.sql"
install -m 0444 "$root/temporal/dynamicconfig/development-sql.yaml" "$dir/dynamicconfig/development-sql.yaml"
{
  printf 'LOCAL_CONFIG_DIR=%s\nSEAWEFS_IMAGE=%s\nMAILPIT_IMAGE=%s\n' "$dir" "$1" "$2"
  for name in H1_MIGRATION H1_EXECUTION H1_VISIBILITY; do
    printf '%s=%s\n' "$name" "$(openssl rand -hex 32)"
  done
} >"$dir/coolify.env"
python3 - "$dir" <<'PY'
import json, pathlib, secrets, sys
p = pathlib.Path(sys.argv[1])
access, secret = secrets.token_hex(16), secrets.token_hex(32)
(p / "s3.json").write_text(json.dumps({"identities":[{"name":"local_operator","credentials":[{"accessKey":access,"secretKey":secret}],"actions":["Admin","Read","Write","List","Tagging"]}]}))
PY
chmod 0444 "$dir/s3.json"
echo 'Prepared protected configuration. Coolify environment: /etc/nuxt-infrastructure/local-backend/coolify.env (root only).'
echo 'No resources deployed. Review and build the PostgreSQL image before import.'
