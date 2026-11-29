#!/usr/bin/env bash
# Run only against explicitly authorised, current addresses.
set -euo pipefail
if [[ $# != 4 ]]; then
  echo "Usage: sudo bash $0 <lan|external> <interface> <4|6> <target>" >&2
  exit 2
fi
mode=$1 iface=$2 family=$3 target=$4
[[ $mode == lan || $mode == external ]] || exit 2
[[ $family == 4 || $family == 6 ]] || exit 2
[[ $EUID == 0 ]] || { echo 'Root required for raw probes'; exit 2; }
command -v nmap >/dev/null
command -v python3 >/dev/null
python3 - "$family" "$target" <<'PY'
import ipaddress, sys
a = ipaddress.ip_address(sys.argv[2])
if a.version != int(sys.argv[1]) or a.is_multicast or a.is_loopback or a.is_unspecified or a.is_link_local:
    sys.exit("Invalid target")
PY
route=$(ip "-$family" route get "$target" oif "$iface")
printf '%s\n' "$route"
[[ " $route " == *" dev $iface "* ]] || { echo 'FAIL: route mismatch'; exit 2; }
if [[ $mode == external && " $route " != *" via "* ]]; then
  echo 'FAIL: external route must use a gateway'; exit 2
fi
args=(-e "$iface" -Pn -n -T4 --max-retries 1 --host-timeout 60s --reason)
[[ $family == 4 ]] || args+=(-6)
tcp=21,22,23,25,53,80,110,135,139,143,443,445,2375,2376,3306,3389,5432,5672,5900,5985,5986,6001,6002,6379,7233,8000,8080,8443,9000,9001
udp=53,123,161,443,500,1900,4500,5353,5355
[[ $family == 6 ]] || udp+=,67,68,137,138
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
date -u
nmap "${args[@]}" -sS -p "$tcp" -oX "$work/tcp.xml" "$target"
nmap "${args[@]}" -sU -p "$udp" -oX "$work/udp.xml" "$target"
python3 - "$work" "$tcp" "$udp" <<'PY'
import sys, pathlib, xml.etree.ElementTree as ET
failed = False
unknown = False
for proto, ports in zip(("tcp", "udp"), sys.argv[2:]):
    root = ET.parse(pathlib.Path(sys.argv[1]) / (proto + ".xml")).getroot()
    expected = len(ports.split(","))
    hosts = root.findall("host")
    finished = root.find("runstats/finished")
    if len(hosts) != 1 or finished is None or finished.get("exit") != "success":
        print(f"UNKNOWN: {proto} incomplete scan")
        unknown = True
        continue
    counts = {}
    for p in hosts[0].findall("ports/port"):
        state = p.find("state").get("state")
        counts[state] = counts.get(state, 0) + 1
    for p in hosts[0].findall("ports/extraports"):
        state = p.get("state")
        counts[state] = counts.get(state, 0) + int(p.get("count"))
    print(proto, counts)
    if counts.get("open", 0):
        failed = True
    if sum(counts.values()) != expected or any(s not in ("open", "closed", "filtered") for s in counts):
        unknown = True
    elif not counts.get("open", 0):
        print(f"PASS: targeted {proto} checks; no open ports")
print("Scope: targeted probes only; not exhaustive or proof against tunnels.")
sys.exit(2 if failed else 3 if unknown else 0)
PY
