# Nuxt Layers Infrastructure

Infrastructure deployment and local acceptance support for Nuxt Layers. **This is not a Nuxt capability layer.**

Governed by [nuxt-layers/architecture](https://github.com/nuxt-layers/architecture) (reviewed master `d8427c2e6d00feb786d1d99b04f2e5060e1d9fa4`; [governing PR #6](https://github.com/nuxt-layers/architecture/pull/6) merged). Infrastructure choices must not leak provider-specific implementations into capability contracts.

## Primary development environment

Use [full Docker Desktop provisioning](docs/DESKTOP-QUICKSTART.md) for the persistent everyday development backend. Provision once with `scripts/start-desktop-stack.ps1` and the reviewed local inputs. Existing containers restart automatically unless manually stopped. Use `scripts/verify-desktop-stack.ps1` for owner-executed protocol and operational gates. See [public connection contract](CONTRACT.md).

Use [Coolify hosting](docs/LOCAL-BACKEND.md) separately for deployment acceptance. Do not run both profiles simultaneously, reuse their credentials or share their data volumes. The following legacy quick start is retained for isolated fixtures, not for the primary development project.

## Current implementation status

**Existing extension image candidate (local development only).** The current implementation provides a PostgreSQL 18 application server, an independently persisted PostgreSQL 18 Temporal compatibility-candidate database, a local Temporal development server and Web UI, plus PowerShell commands. **The application PostgreSQL image is now defined to build AGE, pg_textsearch, pgvector and pgmq from pinned source and install pg_cron from apt; native FTS, pg_trgm, unaccent and ICU complete the search candidate. Earlier revisions passed initial Windows testing; the changed search candidate is unverified. See [search provisioning](docs/POSTGRES-SEARCH.md).** Do not use this development stack in production. Follow `PLAN.md` for extension builds, production-ready Temporal schema management, security and backup acceptance.

## Legacy Windows 11 fixture quick start

Requires Docker Desktop with Linux containers, PowerShell 7 and Docker Compose v2. Docker Desktop must be running.

```powershell
Copy-Item .env.example .env
.\scripts\start.ps1
.\scripts\verify.ps1
```

After cloning the repository, build and enable extensions with `docker compose --env-file .env -f compose/compose.yaml -f compose/compose.dev.yaml build postgres-app`, then `.\\scripts\\install-extensions.ps1` and `.\\scripts\\verify-extensions.ps1`. Full instructions: [PostgreSQL extensions](docs/POSTGRES-EXTENSIONS.md). Run the [functional acceptance suite](docs/POSTGRES-ACCEPTANCE.md) with `.\scripts\test-postgres.ps1` on an isolated local development stack.

Application PostgreSQL: `127.0.0.1:5432` (database `nuxt_layers`). Temporal services are optional; PostgreSQL 18 for Temporal remains a local compatibility candidate pending tests and is not yet upstream-certified:

```powershell
.\scripts\start.ps1 -Temporal
.\scripts\verify.ps1 -Temporal
```

Temporal gRPC: `127.0.0.1:7233`; Temporal Web UI: <http://127.0.0.1:8080>. PostgreSQL used by Temporal is accessible only on the private Compose network. If ports are already in use, set `APP_POSTGRES_PORT`, `TEMPORAL_GRPC_PORT`, or `TEMPORAL_UI_PORT` in `.env`.

```powershell
.\scripts\stop.ps1
.\scripts\reset.ps1 -Confirm
```

`stop.ps1` preserves volumes. `reset.ps1` destroys **both** local PostgreSQL data volumes and requires PowerShell confirmation. Do not reuse local development passwords elsewhere.

## Design boundaries

- The application host supplies all database clients to capabilities; it owns connection setup and credentials.
- The application database and Temporal persistence have separate volumes, database roles and lifecycle management.
- The development Temporal container uses upstream `auto-setup`; production MUST use `temporalio/server` and a controlled, versioned schema migration job.
- A local cache may use UNLOGGED tables only for regenerable data; permanent session, authorisation and outbox records require durable storage.
- `pgmq` transport and LISTEN/NOTIFY signalling must not be mistaken for Temporal persistence or business workflow ownership.
- Do not route infrastructure backups to the production application object-storage bucket; that bucket is reserved for application files and images.
- Production access to PostgreSQL and Temporal must be private, with credential isolation, TLS across trust boundaries, tested backups and explicit deployment approval.

See [local consuming-application connections](docs/APPLICATION-INTEGRATION.md), `PLAN.md` and `RESOURCES.md`. No new runtime acceptance is claimed by the Phase 1 documentation baseline.

### Temporal local acceptance

See [Temporal acceptance](docs/TEMPORAL-ACCEPTANCE.md) for the startup, workflow execution and persistence checks. Do not reuse a populated PostgreSQL 16 Temporal volume with PostgreSQL 18.

## Development baseline

[Eight-phase plan](PLAN.md) · [Requirements INF-R01–INF-R210](docs/REQUIREMENTS.md) · [Artefact traceability](docs/ARTEFACT-TRACEABILITY.md) · [Technology and environment inventory](docs/TECHNOLOGY.md) · [Acceptance gates](docs/ACCEPTANCE.md).

Full local provisioning at zero additional expenditure. Production activation is deferred until agreed local MVP acceptance and explicit owner approval. Mandatory local security failures block production release; production-specific verification remains necessary.

Production is self-hosted and not tied to a supplier: any suitable VPS (Hetzner is one example), with S3-compatible object storage or AWS S3. Data may be held outside the UK where UK data-protection law permits, including in the EU and EEA ([ADR-0014](https://github.com/nuxt-layers/architecture/blob/master/docs/decisions/ADR-0014-hosting-and-storage-providers.md)).
