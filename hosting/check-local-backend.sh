#!/usr/bin/env bash
set -euo pipefail
[[ $EUID == 0 ]] || { echo 'Root required'; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd)
dir=/etc/nuxt-infrastructure/local-backend
systemctl is-active --quiet nuxt-ingress.service
nft list table inet nuxt_ingress >/dev/null
bash "$root/hosting/verify-docker-local.sh"
[[ -f $dir/coolify.env && $(stat -c %a "$dir") == 700 && $(stat -c %a "$dir/coolify.env") == 600 ]] || { echo 'Protected configuration required'; exit 2; }
for key in app-password temporal-password provision.sql s3.json dynamicconfig/development-sql.yaml; do
  [[ -s $dir/$key && ! -L $dir/$key ]] || { echo "Missing configuration: $key"; exit 2; }
done
docker image inspect nuxt-layers/postgres-extended:pg18-dev >/dev/null
# Render privately. Do not print interpolated credentials.
docker compose --env-file "$dir/coolify.env" -f "$root/hosting/compose.local.yaml" config --format json | python3 -c '
import json,sys,re
d=json.load(sys.stdin)
with open(sys.argv[1],encoding="utf-8") as policy:
    runtime=json.load(policy)
app=d["services"][runtime["service"]]
assert app["command"]==runtime["command"] and app["restart"]==runtime["restart"], "Application database runtime differs from shared policy"
expected={"postgres-app":{5432},"postgres-temporal":set(),"temporal":{7233},"seaweedfs":{8333},"mailpit":{1025,8025}}
assert set(d["services"])==set(expected), "Unexpected services"
assert d["networks"]["persistence"]["internal"], "Persistence network must be internal"
for name,s in d["services"].items():
    assert not s.get("privileged") and s.get("network_mode") not in ("host",), "Unsafe container privileges/network"
    assert not s.get("devices"), "Host device access not allowed"
    assert set(s.get("networks",{}))==({"persistence"} if name=="postgres-temporal" else {"persistence","application"} if name=="temporal" else {"application"}), "Unexpected network membership"
    actual=set()
    for port in s.get("ports",[]):
        assert port.get("host_ip")=="127.0.0.1" and port.get("protocol","tcp")=="tcp" and str(port["target"])==str(port.get("published")), "Unsafe port binding"
        actual.add(port["target"])
    assert actual==expected[name], "Unexpected ports"
    if name!="postgres-app":
        assert re.search(r"@sha256:[a-f0-9]{64}$",s["image"]), "Unpinned image"
    assert s.get("restart")=="unless-stopped", "Persistent restart policy required"
print("PASS: exact local service set, loopback ports, separate Temporal persistence and immutable upstream references.")
' "$root/hosting/application-runtime.json"
echo 'Preflight only: no services started. Independent evidence and owner acceptance of residual risks are required before deployment.'
