# Hosting and operator acceptance

Inactive until owner authorises local VM provisioning. No paid services. Use a dedicated Linux VM on existing equipment, not the Windows developer Docker daemon as production assurance. Install reviewed Docker Engine, Compose, Coolify and chrony versions using their official release instructions; record version, digest, provenance and licence. Restrict SSH to authorised operators, disable password login after testing key access, restrict admin interface to private management network, keep database and backup services private. Verify firewall externally from a second machine, not merely via listening socket inspection. Coolify controls deployment; no public Docker socket. Use explicit approved operator identity and audit records; root access alone does not prove IAM authorisation.

Render the inactive database manifest on Linux using a protected environment file and pipe directly into the static policy check (do not save or print rendered secrets):

    set -o pipefail
    docker compose --env-file /protected/infra.env -f hosting/compose.production.yaml config --format json | node hosting/check-production-config.mjs

Policy check does not deploy. Digest, resource, network, port, inline-secret and bounded-log rules are enforced on rendered manifest. Inspect host firewall, disk encryption, secret file modes (0600), independently held encrypted backup target and actual runtime negotiated TLS separately. Do not share a production environment file or use dev overrides.

Run sudo bash hosting/check-local-host.sh and sudo bash hosting/host-alerts.sh. The latter emits local resource conditions and a nonzero status for pressure or missing telemetry; it is not a notification connector. Unknown backup/application/authenticated-time status remains unknown, never inferred from daemon or clock reachability. Review thresholds with owner before enabling optional systemd timer. To enable only on approved local VM, install files from hosting/systemd into /etc/systemd/system, place reviewed checkout at /opt/nuxt-layers/infrastructure, run systemctl daemon-reload and enable --now nuxt-infrastructure-alerts.timer. Inspect journalctl -u nuxt-infrastructure-alerts.service; disable timer to roll back. Bound journal storage using host-specific retention policy. IAM and remote alert delivery remain separate gates.

## Local ACME

Use disposable Pebble and Traefik fixture only, with private network and .test hostnames. Never substitute a public ACME endpoint. Verify trusted issued certificate, hostname isolation, persistence on restart; renewal is a separate acceptance criterion. See test-acme.ps1.

## Release gates requiring external evidence

Coolify local VM and external firewall probe; actual Stripe Sandbox account/connector with explicit zero-cost approval; Storage adapter parity, tenant prefix policy, CORS/lifecycle/quotas; independent protected backup custody and capability-owner erasure/revocation replay; controlled upgrades with approved target versions; signed software provenance and cryptographic inventory; authorised host operator IAM and actual alert routing; provider region/controls after approval. No production activation or blanket acceptance from local fixture passes.

## Owner execution on the dedicated VM

First run `scripts/test-host-policy.ps1` on the Windows development machine. It is a synthetic negative/positive policy fixture and does not provision a VM. On an existing, separately provisioned Linux VM with Docker, Compose, chrony, OpenSSH and Coolify installed, run `sudo bash hosting/verify-linux-host.sh` from the checked-out repository. Exit 2 indicates a failed local check; exit 3 indicates unresolved evidence (expected until external checks are complete). Do not treat a running Coolify container as proof of a deployed application. Use the external management client to verify permitted SSH/key access and denied unauthorised access, private DB ports and admin UI, deploy two disposable synthetic sites through Coolify, verify TLS, route isolation, revision change and rollback, remove both sites, and record the result. No actual VM or Coolify installation is asserted by this repository change. The example chrony configuration is not active and requires an approved source.


## Staged local security provisioning

The Windows WSL baseline was owner-verified with PowerShell 7.7.0 at 6a197b6 (script unchanged from ce0244e): firewall enabled, inbound Block, outbound Allow, loopback enabled, host policy merge disabled, no detected static NAT/portproxy mappings. This is not external reachability evidence.

Keep Debian stopped until router IPv4/IPv6 ingress, UPnP, forwarding and DMZ are reviewed. For a controlled first boot, disconnect physical network access (including Wi-Fi, Ethernet and any mobile tether); retain local console access. Do not reconnect until the reviewed ingress guard and SSH policy are active and existing wildcard container bindings are remediated. Starting WSL can automatically start previously installed Docker and SSH services. Do not run an installer from the internet as root.

- Windows elevated: scripts/setup-local.ps1 performs preflight only; it does not boot WSL.
- In the isolated Debian console, identify interfaces and active services using hosting/inspect-local-security.sh. Review actual external interface name, systemd startup, Docker service flags, installed Coolify Compose layout and key ownership before applying.
- hosting/setup-network-guard.sh local --check <interface> validates candidate nftables rules. --apply changes the live firewall and installs service ordering; console-only and subject to reviewed recovery access. It protects the identified interface, not every possible future interface.
- hosting/setup-ssh.sh --check and hosting/setup-docker.sh --check validate candidates. Apply SSH only after reviewing authorised keys and Match contexts. Apply Docker only after graceful stop of both daemon and socket; existing containers/networks are not changed.
- hosting/setup-coolify.sh --check renders a candidate persistent custom override against existing source files. --apply stages it only; no recreation or pull. Existing custom files, separate proxy Compose files and alternate layouts require review. Do not automatically upgrade or enable public domains, tunnels or webhooks.
- Before reconnecting, review actual service launch and recreate existing wildcard bindings under guard with exact reviewed image versions, preserving volumes. Verify with hosting/verify-docker-local.sh. Run off-host IPv4/IPv6 negative probes, including after restart and deployment. No external isolation claim from static checks.
- Production hosting/setup-production.sh --check <interface> is intentionally preflight-only and exits 3 pending owner approval, provider firewall and private management access. It cannot provision or activate paid resources.

Rollback must be performed from local console with physical uplinks disconnected. Retain Docker original configuration at /etc/nuxt-infrastructure/daemon.json.original if present, retain existing Coolify source and volumes, and never remove the ingress guard while potentially exposed services are running. No production activation or full provisioning completion is claimed by this staged implementation.

## Independent network acceptance (local profile)

Before deployment, after any network/service configuration change, and after upgrades or restart, require the Windows effective policy check (elevated `scripts/setup-local-windows.ps1`), WSL guard and SSH inspection, and `hosting/verify-docker-local.sh`. Confirm that the router has IPv4 and IPv6 SPI enabled, UPnP and WPS disabled, DMZ disabled, no active port forwarding or triggering, no unsolicited IPv6 exceptions and no public administration. Retain supported automatic security updates. Do not reset an ISP-managed router or disable provisioning without approval.

From a separate authorised Linux client with nmap and Python 3 installed, use:

    sudo bash hosting/verify-independent-network.sh lan <interface> 4 <current-host-ipv4>
    sudo bash hosting/verify-independent-network.sh lan <interface> 6 <current-host-ipv6>
    sudo bash hosting/verify-independent-network.sh external <interface> 4 <verified-router-wan-ipv4>
    sudo bash hosting/verify-independent-network.sh external <interface> 6 <current-host-ipv6>

Repeat for every current globally routed host IPv6 address. Confirm ownership of the WAN IPv4 address before scanning; a public egress IP alone does not establish ownership. Check the external client's independent uplink and source address, not merely the route; explicitly bind the scan to that interface. Keep the management uplink intact. Store outputs locally, not public addresses, hardware identifiers or credentials in Git. Script exit 0 means only targeted checks returned closed/filtered; 2 means a detected open port or invalid precondition; 3 means inconclusive evidence. Other nonzero exits are execution failures, not acceptance. UDP open|filtered, incomplete scans, unknown routes and stale addresses are not passes. Do not open an inbound service to make a positive control. Independently inspect router and host filtering and actual UDP listeners; assess wider port coverage and outbound tunnels separately.

Owner evidence, 28 November 2026 (manual commands, prior branch revision 04e9518; new script not yet executed): local Windows/Hyper-V policy, WSL guard restart persistence, Docker publishing, Coolify server validation and loopback listener observations passed. Initial LAN IPv4/IPv6 TCP probes found RPC 135 open and IPv4 UDP 137 responded; persistent explicit Windows block rules were added manually. Retest showed RPC filtered over both families and NetBIOS UDP 137/138 no response (inconclusive). All other targeted LAN TCP checks filtered. Router UI showed enabled IPv4/IPv6 SPI, no DMZ or forwarding/triggering rules, no IPv6 exceptions; owner disabled UPnP and WPS. Linksys cloud management remained active, and direct WAN administration was not independently established. External Raspberry Pi probes over a separately verified mobile USB interface with home Wi-Fi retained: 90 TCP checks filtered across one public IPv4 and two Windows IPv6 addresses; 31 UDP checks open|filtered. Public IPv4 ownership was not explicitly confirmed. These results are limited observations, not exhaustive isolation or production acceptance. No user IP addresses are retained in this record.

Deployment gate: do not create public domains, tunnels, public ACME, webhooks or wildcard bindings. Before any local deployment, review rendered configuration and effective policy; require fresh applicable negative probe evidence and owner resolution or explicit acceptance of residual unknowns. After deployment or upgrade, repeat checks before accepting services for consumption. Stop affected resources safely on new exposure and investigate without disabling the guard. Do not use these local-profile rules as a production firewall specification. Production remains separately authorised.

## Production email transport

Use the approved Zoho CPaaS transactional SMTP reference route only after [email provider activation and acceptance](EMAIL-PROVIDERS.md). No production Mailpit, internet-facing mail server, paid service or live credential is provisioned by the current hosting candidate.

## Application database archive profile (inactive)

The standalone production manifest and optional `hosting/compose.production.backup.yaml` use the same runtime policy as Desktop (`hosting/application-runtime.json`). Before production acceptance, supply the reviewed digest-qualified application pgBackRest derivative, an existing independent backup repository volume, separate cipher secret and the approved database operator role. Verify actual file-secret ownership and access by the PostgreSQL runtime UID (Compose bind-file secret mode/UID options do not establish this), no host/public access, repository encryption and independent custody. Render both files together using the existing private config checker, initialise the stanza and establish separately approved scheduling, retention, archive, backup and recovery evidence. No production backup schedule, volume, secret or activation is implied by the overlay. The base manifest remains available for review but is not a complete production installation.
