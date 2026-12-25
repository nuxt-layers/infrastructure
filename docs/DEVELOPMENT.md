# Everyday development backend

Docker Desktop with Linux containers on Windows is the primary development environment. Native Debian Docker and Coolify remain the separate hosting acceptance environment; do not run both backend stacks concurrently. No production activation or paid infrastructure is required.

For the complete Desktop profile, follow [full provisioning](DESKTOP-QUICKSTART.md). The commands below are the legacy core-only profile.

## First provisioning

Keep existing hosting data and configuration. Gracefully stop any native Debian Docker workloads before switching engines; do not delete their volumes or use Docker Desktop integration for the Debian distribution running the separate native engine. Start Docker Desktop and select desktop-linux. In elevated PowerShell 7 from this repository:

    docker context use desktop-linux
    .\scripts\start-development.ps1 -AcceptLocalResidualRisk

The switch explicitly accepts the limited local development exposure evidence, not production readiness. Existing LAN and public tests were conducted against the native Debian/Windows environment, not Docker Desktop. Before making the backend available to applications, obtain fresh targeted independent probes against this profile and resolve or explicitly accept remaining limitations. UDP silence, incomplete port coverage, Linksys cloud management, unconfirmed public IPv4 ownership and outbound tunnels remain distinct unknowns. Do not use untrusted clients, real customer data or public routes.

The script verifies Windows policy, selects only the Desktop engine, prepares credentials in %LOCALAPPDATA%\NuxtLayers\development with a restricted Windows ACL, uses the shared hosting/compose.local.yaml, builds the PostgreSQL image if absent, creates persistent containers and initialises the Temporal schemas and default namespace. The operator and Docker daemon are trusted; secrets in container environment and bind mounts are not production secret custody. Do not transmit or commit the local files. A failed or partial initialisation must be reconciled without deleting volumes or regenerating credentials. Do not reuse fixture volumes.

## Everyday use

Start Docker Desktop; the existing containers have restart policy unless-stopped. If manually stopped, start the project again in Docker Desktop or rerun the provisioning command. Do not use Delete or down --volumes. Verify availability with:

    .\scripts\verify-development.ps1

This checks container policy and TCP connectivity, not full protocol acceptance. Docker Desktop startup does not prove readiness; wait for services before starting dependent applications.

| Service | Host endpoint |
| --- | --- |
| Application PostgreSQL | 127.0.0.1:5432 |
| Temporal frontend | 127.0.0.1:7233 |
| SeaweedFS S3 | http://127.0.0.1:8333 |
| SMTP capture | 127.0.0.1:1025 |
| Mailpit UI | https://mailpit.development.test (assessed Desktop profile); legacy synthetic-only profile: http://127.0.0.1:8025 |

Temporal persistence has no published port. See LOCAL-BACKEND.md for shared configuration boundaries and APPLICATION-INTEGRATION.md for host-owned clients. Bootstrap database and S3 operator identities are not consumer runtime identities. The full Desktop profile now contains scoped credential provisioning, backup tooling, prepared Jena runtime and authenticated Temporal configuration; see the full provisioning guide. Owner integrated acceptance remains outstanding. Do not activate backup automation until a protected independent backup destination and restore procedure are established.

## Hosting profile

See LOCAL-BACKEND.md and HOSTING-OPERATIONS.md. Keep its volumes and credentials separate from Docker Desktop; use the same underlying service composition, not simultaneous deployment. Production activation remains deferred.
