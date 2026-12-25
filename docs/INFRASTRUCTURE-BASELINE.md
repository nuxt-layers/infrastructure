# Installation baseline and reconciliation boundaries

Reviewed 13 December 2026 against repository and the owner's read-only Desktop inventory. One installation has one independent technical and security authority; Compose groups are lifecycle boundaries, not separate installations. Docker Desktop is a disposable development environment. Retain the separate native Linux installation boundary and never transfer local credentials, data or trust into production.

| Responsibility | Desktop clean candidate | Native/production VPS target |
|---|---|---|
| Management | Coolify 4.7.10 derivative, private PostgreSQL 15.20 and Valkey 7.2.17 behind existing redis service alias | Native Coolify; separate control DB/cache; verify Valkey compatibility and independent management recovery before adoption |
| Ingress | Traefik 3.8.2, CoreDNS 1.15.0, nginx 1.30.9 local synthetic site and local CA | One reviewed Traefik, native/public DNS, ACME/private PKI; local fixtures excluded |
| Application persistence | PostgreSQL 18.7 extended image, pgBackRest 2.60.1 | Same reviewed extension and archive runtime; independent repository |
| Workflow | Temporal server and matching admin-tools 1.32.3, separate PostgreSQL 18.7, mTLS and JWKS | Inactive private workflow profile, explicit initial migration and separate backup/key custody |
| Object storage | SeaweedFS 4.57 | S3-compatible storage or AWS S3; common Storage contract, separately approved resources and recovery |
| Email | Mailpit 1.35.1 synthetic | Approved Zoho CPaaS transactional transport; no live activation here |
| Recovery | pgBackRest, restic 0.20.0, separate keys and scoped database/file/object repositories | Same recovery principles and independently held protected repositories |
| UTC | Existing Windows Time plus authenticated chrony NTS witness | Native Linux chrony/NTS, same qualified evidence contract |
| Maintenance | One reviewed .NET SDK 10.0 manifest, separate bounded credential and ingress workers | Equivalent independently credentialed native workers; verify operation and recovery |
| Node/ontology | Host full ICU; verified Jena archive and locked Java runtime | Same reviewed application runtime and ontology contract |

## Version and compatibility decisions

- PostgreSQL 18.7 retained; pg_textsearch 1.6.1 and pgvector 0.8.7 selected. Existing 1.5.1 indexes require repair when upgraded; new installs start without historical indexes. AGE 1.8.0 PG18 release candidate and pg_cron 1.6.8 retained; PGMQ 1.13.2 selected with explicit migration for existing application database upgrades.
- Coolify [4.7.10](https://github.com/coollabsio/coolify/releases/tag/v4.7.10) retains the verified source hook used by the Desktop adapter. Valkey [7.2.17](https://github.com/valkey-io/valkey/releases/tag/7.2.17) stays within the Redis 7.2-compatible lineage and permissive licence; no Redis 7.4 data migration is claimed. Validate Laravel queues, sessions, realtime and restart.
- Temporal [1.32.3](https://github.com/temporalio/temporal/releases/tag/v1.32.3) uses the production server image, embedded configuration and separate schema tool. Initial execution and visibility schemas are 1.19 and 1.14. The [upstream persistence matrix](https://docs.temporal.io/temporal-service/persistence) does not list PG18 among tested PostgreSQL releases. Keep PG18 as an explicit compatibility acceptance candidate, not an upstream-supported guarantee. Existing workflow histories require an independently reviewed multi-version migration and recovery path; never apply this fresh bootstrap to existing data.
- Select supported Traefik 3.8.2 instead of 3.6.2. Fresh registry selections include nginx 1.30.9, CoreDNS 1.15.0, SeaweedFS 4.57, Mailpit 1.35.1 and restic 0.20.0. Their actual manifests, transitive packages, licences, provenance and vulnerabilities must be reviewed at preparation.
- The .NET SDK 10.0 stream is resolved once into the new immutable lock; the two workers already share image layers but require different credentials and failure isolation. No unverified lean replacement has been selected. AGE remains a release candidate. Existing Java, Jena, Docker CLI, AWS CLI and native host inputs retain their reviewed selections unless explicitly revised. Exact apt dependency closure and platform availability remain preparation gates.

The source selections are recorded in desktop/images.sources.json. Registry references are resolved into a generation-specific immutable lock; source tags are not deployment digests. No live provider replacement has been performed.

## Production workflow candidate

Compose the application base and archive overlay with hosting/compose.production.temporal.yaml. Validate the rendered configuration, including the workflow profile, using hosting/check-production-config.mjs without displaying secrets. Use distinct external archive volumes, actual Linux ownership and separate protected key custody. Certificates must cover the workflow service name. Only authorised workers join workflow_client; never share workflow_persistence or workflow_security with application workloads.

Fresh database setup requires the additional one-time hosting/compose.production.temporal-init.yaml overlay. Start only postgres-temporal with it after verifying the volume is new; the entrypoint creates scoped roles and databases from mounted secrets. Explicitly initialise the archive stanza, execute the matching temporal-migrate job once using the migration profile, and apply temporal/hardened/finalise.sql through local bootstrap psql. Confirm the exact schema versions, migration NOLOGIN and runtime privilege denial. Remove the bootstrap overlay from the ordinary deployment, recreate only the database to detach migration secrets, verify archive and recovery, then explicitly activate the workflow profile. Never rerun the initial migration job against partially initialised or existing databases. This is a reviewed candidate procedure, not execution evidence; the native operator must validate actual container UID/file access, mTLS, JWT denial and workflow replay before use.

Native Coolify management, ingress ownership, external provider assurance, monitoring, backup retention/restore and complete host deployment acceptance remain outstanding. No paid activation or production equivalence is implied.

## Operator lifecycle

Follow INFRASTRUCTURE-LIFECYCLE.md. Prepare the fresh candidate before retirement, review exact identities and dependencies, preview the destructive boundary and explicitly authorise removal of only the disposable installation. Retain host UTC, independent recovery custody and unrelated resources. Existing operational installations must use DESKTOP-UPGRADE.md and separately reviewed provider migrations. Complete acceptance with synthetic data, independent restore, restart and owner isolation evidence.
