# Desktop operator administration

The development-only interface profile is provisioned during the assessed installation, after development and management providers. No production Compose definitions are changed. pgAdmin 9.20.0 and Valkey Admin 1.4.0 are additional runtime images, resolved to immutable digests, assessed and subject to the same security gate as other providers. No pull or build occurs at installation.

| Interface | URL |
| --- | --- |
| Coolify | http://127.0.0.1:8000 |
| Mailpit | http://127.0.0.1:8025 |
| pgAdmin | https://pgadmin.development.test |
| Valkey Admin | https://valkey-admin.development.test |
| Traefik Dashboard | https://traefik.development.test/dashboard/ |
| SeaweedFS Admin | https://seaweed-admin.development.test |
| SeaweedFS Filer | https://seaweed-filer.development.test |
| SeaweedFS Master | https://seaweed-master.development.test |
| SeaweedFS Volume | https://seaweed-volume.development.test/ui/index.html |

Configure the exact synthetic hostnames listed above to resolve to 127.0.0.1 in the operator's browser environment and trust the local ingress CA explicitly. Do not disable TLS verification. The ingress leaf renews under the existing worker. Sign into the TLS gate as `operator` using the protected `%LOCALAPPDATA%\NuxtLayers\support\administration\operator-password` file. pgAdmin also requires `operator@development.test` and its independent `pgadmin-password` file in the same directory. Keep these credentials under operator control; never copy them into application configuration or source control. The password files are generated locally once. The proxy receives only a bcrypt hash. No UI gets database bootstrap passwords or Valkey credentials automatically.

pgAdmin has three server registrations (application, Temporal and Coolify PostgreSQL). Enter the approved PostgreSQL identity and password for the selected database, or register an independently scoped owner identity. In Valkey Admin add a password-authenticated standalone connection to `control-relay:6379` using the existing authorised control-plane Valkey credential. The browser interfaces have no published container ports; the TCP relays preserve provider authentication and connect only to their respective provider network. The dashboard uses the authenticated router, never Traefik's insecure API port.

Run `scripts/verify-desktop-administration.ps1` for TLS, unauthenticated refusal, authenticated route and container boundary observations. Independently exercise pgAdmin connections with authorised and unauthorised database identities, Valkey connection with correct and incorrect credentials, dashboard actual ingress routes, and restart continuity. Do not treat an HTTP response as evidence of actual provider operation.

SeaweedFS raw storage endpoints use a private network and the application sees only the original S3 endpoint through a TCP relay. The native Admin UI has its own operator login (password in `seaweed-admin-password`); master, filer and volume routes require the HTTPS operator gate. Verify application-network denial of raw storage ports, scoped S3 authentication, actual native views and recovery after provider recreation. The approved remaining interfaces are Temporal Web UI (must preserve existing mTLS and namespace-scoped JWT authorisation) and stronger authentication of existing local Mailpit. These are not declared implemented or accepted by this profile. Do not publish raw ports or relax provider authentication to enable them.
