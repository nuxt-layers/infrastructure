# Local ingress support

Use reviewed digest-qualified TRAEFIK_IMAGE and COREDNS_IMAGE entries in the local image-lock JSON. Run start-desktop-support.ps1 -ImageLock <path> then verify-desktop-support.ps1. All published bindings are loopback. The dedicated DNS server listens on port 5353 and does not become the Windows system resolver. It serves only the synthetic development.test zone. The initial ingress route is a health-only fixture, not a Site Hosting binding or a Coolify-managed application.

The generated certificate is a 30-day explicitly trusted self-signed leaf for the initial route. No machine trust store modifications, public CA or ACME account. Clients must supply the certificate explicitly. Renewal, dynamic authorised site bindings and local CA integration are separate operational obligations. The development project is intentionally not attached to ingress by default. Do not expose the Coolify control plane through this route.

Containers persist and restart with Docker Desktop unless explicitly stopped. Native Debian is unchanged.
