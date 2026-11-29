# Persistent local development backend

This is an owner-executed local deployment candidate, not production. Use the existing hardened Debian WSL native Docker and Coolify installation. No paid service, public domain, public CA, tunnel or webhook. Never point at an existing disposable fixture volume. Apply the pre/post-deployment controls in [HOSTING-OPERATIONS.md](HOSTING-OPERATIONS.md); unresolved independent isolation evidence requires owner acceptance before activating resources.

## Prepare from the checked-out candidate

In the existing Debian console (keep WSL running), use the repository root:

    sudo bash hosting/prepare-local-backend.sh
    sudo docker build -t nuxt-layers/postgres-extended:pg18-dev postgres
    sudo bash hosting/check-local-backend.sh

The preparation command defaults to the previously owner-tested immutable SeaweedFS and Mailpit references; it creates protected configuration only once. A failed preparation or existing configuration must be reconciled, never deleted or regenerated blindly. The local image must be built from the reviewed Dockerfile, not pulled. Retain exact commit and local image ID. No passwords or rendered Compose output should enter Git, chat, build logs or browser-visible Nuxt configuration. Root and Coolify operators are trusted locally. Mounted secret files are readable inside their intended containers and protected by the root-only parent on the host. Temporal runtime role passwords are present in the operator-controlled container environment. This is not a production secrets scheme.

## Create the resource in Coolify

Use project Nuxt Layers Infrastructure, environment development, existing localhost destination. Use a Git-based Docker Compose Application with the reviewed branch/revision and Compose path `/hosting/compose.local.yaml`. Under Advanced > Docker compose > Compose deployment select Raw (deploy file as-is), if available. Disable automatic deployment, preview deployments and all domains. Do not connect to a shared/predefined network. If raw deployment is unavailable, stop before deploying; a normal service parser can modify networks and mount behaviour. Enter the six environment entries from the protected `/etc/nuxt-infrastructure/local-backend/coolify.env` locally (never transmit them to AI or commit). The manifest contains no proxy labels or public service URLs. Check actual deployable definition against the reviewed file, especially exact loopback bindings, volume paths and the isolated Temporal persistence network. Do not enable any external endpoints. Resolve port conflicts without changing the loopback boundary. Do not start until owner accepts remaining security limitations. Deploy only the reviewed revision; do not enable automatic Git pulls.

After deployment, in Debian:

    sudo docker ps --format '{{.Label "com.docker.compose.project"}} {{.Label "com.docker.compose.service"}} {{.Status}}'
    sudo bash hosting/verify-docker-local.sh

Use the actual project name displayed for the local stack:

    sudo bash hosting/initialise-local-temporal.sh <project-name>

Temporal intentionally waits until explicit schema provisioning is finalised. The script rejects partial or unexpected database state, verifies the expected versions and disabled migration identity, then releases startup. Do not remove the gate or reinitialise databases automatically. The ready marker is specific to this deployment and its volumes: before restore, volume replacement or migration, stop Temporal and remove the marker under controlled maintenance, validate the recovered schema/roles, then recreate it through the initialisation script. Restart and rollback must preserve named volumes and configuration; never select Delete volumes. The hardened H2 TLS/JWT configuration remains a separate integration task. No production or untrusted-client use of the local Temporal frontend.

Register the default namespace using the existing local SDK bootstrap command after frontend readiness. From Windows PowerShell, in the repository:

    Set-Location tests/temporal
    pnpm install --frozen-lockfile
    $env:TEMPORAL_ADDRESS = '127.0.0.1:7233'
    pnpm exec tsx src/hardened-bootstrap.ts
    Remove-Item Env:TEMPORAL_ADDRESS
    Set-Location ../..

Keep WSL open. Confirm Windows loopback forwarding, functional readiness and independent post-deployment checks; a running container alone is insufficient. Review actual published mappings after deployment and stop affected resources safely if they deviate.

## Host connections (local only)

| Facility | Windows host endpoint | Same-stack endpoint |
| --- | --- | --- |
| Application PostgreSQL | 127.0.0.1:5432 | postgres-app:5432 |
| Temporal frontend | 127.0.0.1:7233 | temporal:7233 |
| S3-compatible storage | http://127.0.0.1:8333 | http://seaweedfs:8333 |
| SMTP capture | 127.0.0.1:1025 | mailpit:1025 |
| Mailpit UI | http://127.0.0.1:8025 | mailpit:8025 |

Endpoints are intended, not yet verified through WSL forwarding. PostgreSQL database nuxt_layers; bootstrap identity is operator only. Provision owner-scoped migration/runtime/diagnostic roles using postgres/provision/owner.sql and owner migrations; do not share bootstrap credentials. Enable optional vector extension only for approved consumers. The S3 operator identity is for provisioning; allocate owner-scoped bucket credentials and verify denial before consumer use. Mailpit is synthetic capture, not a real outbound mail provider. Temporal Gateway remains the public provider-neutral boundary. Jena is an isolated reasoning runtime, not a generic remote SPARQL server. See [APPLICATION-INTEGRATION.md](APPLICATION-INTEGRATION.md).

Integrated backup, restore, Jena consumption, scoped consumer credentials, authentication/TLS integration and real consumer acceptance remain implementation obligations. Do not treat this deployment candidate as completed infrastructure. Production Hetzner remains deferred.
