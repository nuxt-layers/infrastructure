# Desktop operator administration

The assessed Desktop installation provisions all of the following. No production Compose definitions are changed. pgAdmin 9.20.0, Valkey Admin 1.4.0 and Temporal Web UI 2.60.1 use pinned upstream images, with distribution security updates in prepared derivatives and the same exact-image security assessment as every other provider.

| Interface | URL |
| --- | --- |
| Coolify | http://127.0.0.1:8000 |
| Mailpit | https://mailpit.development.test |
| pgAdmin | https://pgadmin.development.test |
| Valkey Admin | https://valkey-admin.development.test |
| Traefik Dashboard | https://traefik.development.test/dashboard/ |
| SeaweedFS Admin | https://seaweed-admin.development.test |
| SeaweedFS Filer | https://seaweed-filer.development.test |
| SeaweedFS Master | https://seaweed-master.development.test |
| SeaweedFS Volume | https://seaweed-volume.development.test/ui/index.html |
| Temporal Web UI | https://temporal-ui.development.test |

## Operator access

Resolve the exact synthetic hostnames to 127.0.0.1 in the operator browser environment (for a local hosts-file configuration, the exact names are listed in the table; include ingress.development.test for the ingress fixture) and explicitly trust the protected local ingress CA at `%LOCALAPPDATA%\NuxtLayers\support\authority\ca.crt` in that browser profile. The included CoreDNS server is authoritative on 127.0.0.1:15353; it is not the Windows system resolver. Do not disable certificate verification, install the CA system-wide, configure wildcard DNS or alter public DNS. The ingress worker renews leaves; authority rotation remains explicit.

All HTTPS interfaces require the username `operator` and the generated password in `%LOCALAPPDATA%\NuxtLayers\support\administration\operator-password`. Coolify retains its own explicit onboarding and credentials. The HTTPS gate receives only a bcrypt hash. pgAdmin additionally requires `operator@development.test` and its independent `pgadmin-password` file in the same directory. SeaweedFS Admin additionally requires `operator` and `seaweed-admin-password`. Credentials are generated locally once, protected by the installation ACL and not printed or committed.

pgAdmin pre-registers the three PostgreSQL instances. Enter the authorised database identity and password for the selected server, or register an independently scoped owner identity. Valkey Admin uses a password-authenticated standalone connection to `control-relay:6379`; enter the authorised control-plane Valkey credential. No UI receives database bootstrap or Valkey credentials automatically. Valkey Admin Web mode deliberately has no exposed port or application-network membership.

SeaweedFS master, filer and volume interfaces are operator-only. Native administration is on the isolated object network; the consumer-facing S3 alias/port and bucket credentials are unchanged. Mailpit's web/API listener is on an isolated mail network; SMTP on 127.0.0.1:1025 and mailpit:1025 is unchanged. The former unauthenticated 8025 host listener is retired in this profile. Traefik exposes its authenticated dashboard, not its insecure API port.

Temporal Web UI uses its own mTLS client certificate, hostname verification and a 30-minute signed system-reader token. The private gateway authenticates the operator before injecting the token; it never grants write, worker or administrative rights. A system-reader can inspect all namespaces: this is explicitly an infrastructure operator diagnostic identity, not a consumer identity. No bearer is provided to the browser or the public dashboard. The existing network-disabled renewal worker renews the token every ten minutes; Temporal leaf/authority rotation includes the dedicated UI certificate. Consumer JWT and mTLS policy remains unchanged.

## Acceptance

Run `scripts/verify-desktop-administration.ps1` (also invoked by the full Desktop support verifier) to establish trusted TLS, refusal of missing and incorrect operator credentials, authenticated route responses, live Temporal namespace response and application-network isolation. Then verify actual provider behaviour using synthetic resources: pgAdmin access to all three approved databases with intended roles and denial with invalid credentials; Valkey password and actual key/metrics inspection; SeaweedFS admin login, native views, scoped S3 operations and raw-port denial from the application network; Mailpit SMTP capture and inspection, with direct application-network web access refused; Traefik applied routes; Temporal namespace and history access, denial of writes and normal consumer namespace isolation. Confirm the UI credential refresh and restart continuity using the existing development readiness procedure. Record results against INF-ADMIN-01. HTTP responses and container state alone do not establish provider functionality.

Keep all operator sessions and secrets local; do not use production or real customer data. Maintain CLI bootstrap and recovery. Upgrade or retire these interfaces only through the reviewed Desktop lifecycle.
