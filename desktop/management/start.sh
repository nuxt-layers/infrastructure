#!/bin/sh
set -eu
umask 077
test -s /run/management/authorized_key
# A single operator-generated Ed25519 key, never a shared upstream key.
awk 'NF && ($1 != "ssh-ed25519" || NF < 2) {exit 1} END {if (NR != 1) exit 1}' /run/management/authorized_key
install -m 0600 /run/management/authorized_key /root/.ssh/authorized_keys
ssh-keygen -l -f /root/.ssh/authorized_keys >/dev/null
# Persist host identity across recreation.
mkdir -p /run/sshd /host-keys
if [ ! -f /host-keys/ssh_host_ed25519_key ]; then
  ssh-keygen -q -t ed25519 -N '' -f /host-keys/ssh_host_ed25519_key
fi
test -d /object-control
test -d /monitor
test "$(cat /data/coolify/.nuxt-layers-persistent-v1)" = nuxt-layers-desktop-persistent-v1
test "$(cat /data/coolify/backups/.nuxt-layers-persistent-v1)" = nuxt-layers-desktop-persistent-v1
/usr/local/bin/object-maintenance.sh &
/usr/local/bin/monitor.sh &
exec /usr/sbin/sshd -D -e -h /host-keys/ssh_host_ed25519_key -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no -o PermitRootLogin=prohibit-password -o AllowTcpForwarding=no -o AllowAgentForwarding=no -o X11Forwarding=no -o PermitTunnel=no -o AllowUsers=root
