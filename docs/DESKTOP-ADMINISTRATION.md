# Desktop operator administration

The development-only interface profile is provisioned during the assessed installation, after development and management providers. No production Compose definitions are changed. pgAdmin 9.20.0 and Valkey Admin 1.4.0 are additional runtime images, resolved to immutable digests, assessed and subject to the same security gate as other providers. No pull or build occurs at installation.

| Interface | URL |
| --- | --- |
| Coolify | http://127.0.0.1:8000 |
| Mailpit | http://127.0.0.1:8025 |
| pgAdmin | https://ingress.development.test:8444 |
| Valkey Admin | https://ingress.development.test:8445 |
| Traefik Dashboard | https://ingress.development.test:8446/dashboard/ |

Configure the existing exact synthetic hostname to resolve to 127.0.0.1 in the operator's browser environment and trust the local ingress CA explicitly. Do not disable TLS verification. The ingress leaf renews under the existing worker. Sign into the TLS gate as `operator` using the protected `%LOCALAPPDATA%\NuxtLayers\support\administration\operator-password` file. pgAdmin also requires `operator@development.test` and its independent `pgadmin-password` file in the same directory. Keep these credentials under operator control; never copy them into application configuration or source control. The password files are generated locally once. The proxy receives only a bcrypt hash. No UI gets database bootstrap passwords or Valkey credentials automatically.

pgAdmin has three server registrations (application, Temporal and Coolify PostgreSQL). Enter the approved PostgreSQL identity and password for the selected database, or register an independently scoped owner identity. In Valkey Admin add a password-authenticated standalone connection to `control-relay:6379` using the existing authorised control-plane Valkey credential. The browser interfaces have no published container ports; the TCP relays preserve provider authentication and connect only to their respective provider network. The dashboard uses the authenticated router, never Traefik's insecure API port.

Run `scripts/verify-desktop-administration.ps1` for TLS, unauthenticated refusal, authenticated route and container boundary observations. Independently exercise pgAdmin connections with authorised and unauthorised database identities, Valkey connection with correct and incorrect credentials, dashboard actual ingress routes, and restart continuity. Do not treat an HTTP response as evidence of actual provider operation.

The approved remaining interfaces are Temporal Web UI (must preserve existing mTLS and namespace-scoped JWT authorisation), SeaweedFS Admin/Filer/Master/Volume (must isolate raw storage APIs from the application network), and stronger authentication of existing local Mailpit. These are not declared implemented or accepted by this profile. Do not publish raw ports or relax provider authentication to enable them.
