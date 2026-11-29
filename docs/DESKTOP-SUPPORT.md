# Local DNS and ingress

The persistent Traefik and CoreDNS services bind only 127.0.0.1:443 and 127.0.0.1:15353 (TCP/UDP). DNS serves an authoritative development.test zone with exact registered address records, returns NXDOMAIN for unknown names and refuses other zones, and is not the Windows system resolver. No public CA or machine trust-store modification. The protected ingress authority signs 30-day exact-host leaves and the maintenance task renews leaves before expiry. Only certificates and leaf keys, never the signing authority, are mounted into Traefik. CA renewal remains explicit.

The fixture ingress.development.test is always present. The operator can publish or withdraw an exact synthetic route using the protected registry revision and an already approved target alias on nuxt-layers-support_ingress:

    .\scripts\configure-desktop-ingress.ps1 -Operation Publish -Hostname app.development.test -TargetAlias app -TargetPort 3000 -ExpectedRevision 0 -AcceptRouteChange

Use -Operation Withdraw with the exact current revision and hostname to remove the route. The operation emits desired-written-not-protocol-verified, not Site Hosting activation evidence. Verify the actual hostname, route target, TLS identity and withdrawal separately before recording an applied binding. Never attach arbitrary workloads to ingress or route the control plane, database or operator-only endpoints. Unknown host and SNI must fail; each route has a separate TLS option identity to support domain-fronting rejection. Local hostname claims do not prove tenant ownership.

Run verify-desktop-support.ps1 for the initial DNS/TLS fixture and unknown-name refusal. These checks require Node.js. Old self-signed leaf clients must explicitly switch to support/authority/ca.crt after approved trust migration. No native Debian changes.
