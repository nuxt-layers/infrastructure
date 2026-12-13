# Installation baseline and reconciliation boundaries

Baseline reviewed 13 December 2026. One installation has one independent technical and security authority; Compose groups are lifecycle boundaries, not separate installations. Retain standalone Compose definitions for Coolify raw import and enforce shared application-runtime policy. The production configuration is an inactive candidate, not an installed equivalent.

| Responsibility | Desktop provision | Hetzner target | Reconciliation |
|---|---|---|---|
| Deployment management | Coolify, separate control DB, internal Redis and Desktop management-host | Native Linux Coolify, separate control DB and compatible cache | Preserve existing control-plane state; management-host is Desktop-specific; evaluate Valkey only for internal compatibility |
| Ingress | Independent Traefik, local CA, CoreDNS and synthetic site | One reviewed Traefik, public/private DNS, ACME/private PKI | Decide proxy ownership and rehearse cutover; synthetic site on demand after equivalent acceptance |
| Application database | Extended PostgreSQL 18 plus pgBackRest derivative | Same reviewed image and archive runtime, private network and independent recovery repository | Staged application upgrade; no volume replacement |
| Workflow | Temporal with private PostgreSQL 18, mTLS and JWKS | Same approved server, migrations, database major, scoped identities and protected keys | Establish supported server/DB matrix and controlled schema upgrade path; no automatic schema migration |
| Object storage | SeaweedFS S3 | Hetzner S3 | Same Storage contract, scoped resources, separately approved independent recovery |
| Email | Mailpit synthetic; separately authorised live acceptance | Zoho CPaaS | See EMAIL-PROVIDERS.md; no live credentials or external relay by default |
| UTC | Native Windows clock plus independent chrony NTS witness | Native Linux chrony/NTS | Same qualified evidence contract; not duplicate time authority |
| Maintenance | Separate credential and ingress workers, scoped backup/monitoring | Portable, bounded runtime with independent credentials and failure isolation | Preserve existing schedules until equivalent runtime passes |
| Node application | Host full ICU | Same reviewed runtime and ICU | Verify actual deployment image; not a separate infrastructure service |

## Release reconciliation

Check actual running image IDs, binary versions, immutable source/registry references, dependency closure, licences and advisories before changing providers. A newer major/minor is not automatically the safest compatible patch. Retain current working services until a reviewed transition exists. Observed upstream release candidates are not pins or deployment authorisation.

| Component | Accepted repository baseline / candidate | Review decision |
|---|---|---|
| PostgreSQL | 18.7 | [Current patch of 18](https://www.postgresql.org/support/versioning/); no major migration |
| pg_textsearch | 1.6.1 | [Released 5 December](https://github.com/timescale/pg_textsearch/releases/tag/v1.6.1); fixes ranking, RLS and VACUUM; explicit repair of earlier indexes |
| pgvector | 0.8.7 | Security-patched 0.8 line; new 1.0 major is a separate compatibility/relevance evaluation |
| AGE, PGMQ, pg_cron | Existing recorded pins | Preserve while validating the search candidate; review their supported patch and ABI independently |
| pgBackRest | Existing installed exact package | Preserve during application change; verify actual package and independent recovery before separate patch upgrade |
| Coolify | Existing 4.7.9 derivative | [4.7.10](https://github.com/coollabsio/coolify/releases/tag/v4.7.10) available; review upstream Docker Desktop adaptation, schema, dependencies and restore path before adopting |
| Temporal | Existing 1.27.2 candidate | [1.32.3](https://github.com/temporalio/temporal/releases/tag/v1.32.3) available; evaluate supported intermediate minor upgrades and schema migrations, not a direct jump; upstream [persistence matrix](https://docs.temporal.io/temporal-service/persistence) does not currently list PG18 as tested |
| Valkey | Not deployed | [9.2.2](https://github.com/valkey-io/valkey/releases/tag/9.2.2) available; select compatible version after control-plane queue/session/realtime and persistence acceptance, not solely highest version |
| Other providers and maintenance images | Existing immutable image lock | Actual installed identities, safe compatible patch releases, source/licence and resource evidence required |

## Upgrade order and acceptance

1. Collect read-only inventory using DESKTOP-UPGRADE.md. Reconcile actual runtime and repository baseline before any live mutation.
2. Prepare, rehearse and apply the isolated application database candidate with retained original recovery evidence. Complete provider and owner acceptance.
3. Reconcile management control plane, cache, ingress and maintenance candidates with independent backup/restore and rollback. Do not alter other running providers as part of the search upgrade.
4. Establish production-compatible Temporal server and controlled migration path. Preserve execution and visibility databases, roles, mTLS and JWT behaviour. Rehearse each supported transition and suspended-workflow recovery before cutover.
5. Complete production provider definitions, secret provisioning, budgets, external provider assurance, backups, monitoring and deployment verification using existing contracts; no paid activation without approval.
6. Consolidate installation lifecycle and accept Desktop, native Linux and Hetzner independently. Preserve legitimate local-only fixtures, never copy live credentials or data between environments.

No runtime inventory has been collected from the owner's machine. No full installation, provider replacement or production readiness is claimed. See DESKTOP-UPGRADE.md for the first executable stage and CONTRACT.md for the current public contract.
