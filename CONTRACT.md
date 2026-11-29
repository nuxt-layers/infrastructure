# Infrastructure public connection and lifecycle contract

Infrastructure is the host build and operational specification, not a Nuxt capability or business persistence owner. Governing architecture: [Infrastructure](https://github.com/nuxt-layers/architecture/blob/master/docs/infrastructure/infrastructure/infrastructure-record.md). Consumers receive only their own host-supplied server-side connections. No provider secrets enter client bundles, source control or diagnostics.

## Docker Desktop local connections

| Resource | Windows host endpoint | Scope / supplied material |
| --- | --- | --- |
| Application PostgreSQL | 127.0.0.1:5432 / nuxt_layers | Separate owner migration, runtime and diagnostic JSON files (schema in desktop/contracts); never bootstrap credentials |
| Temporal | 127.0.0.1:7233 | H2 mutual TLS and signed namespace-scoped JWTs when configured via start-development -ImageLock; new-desktop-temporal-consumer.ps1 and temporal-consumer.schema.json. Legacy H1 is synthetic-only. |
| S3 | http://127.0.0.1:8333 | Scoped bucket connection via new-desktop-object-owner.ps1 and object-owner.schema.json; operator credential is never a runtime consumer credential |
| SMTP / mail inspection | 127.0.0.1:1025 / http://127.0.0.1:8025 | Synthetic mail only; no external relay or real personal data |
| Ingress | https://ingress.development.test:443 | Explicit local CA trust, exact synthetic registry and revisioned operator route configuration; desired state is not applied Site Hosting evidence |
| DNS | 127.0.0.1:15353 TCP/UDP | Synthetic development.test zone; explicit resolver |
| Coolify | http://127.0.0.1:8000 | Local authorised workstation infrastructure operators only; never application credentials |
| Ontology | scripts/invoke-desktop-ontology.ps1 | Prepared or explicit-archive bounded network-disabled Jena invocation; owner-provided Turtle and SHACL, exit 2 means nonconformance |

Containers use their explicitly assigned networks, not Windows loopback. Do not join the private Temporal database or Coolify control networks. Host composition translates these provider details into each artefact's public ports.

## Lifecycle

- Provision: scripts/start-desktop-stack.ps1; explicit local risk and management authority acknowledgements, reviewed image lock and initial recovery/ontology inputs. See docs/DESKTOP-QUICKSTART.md.
- Allocate database owner: scripts/new-desktop-database-owner.ps1. Owner creates schema migrations, grants, RLS and business/outbox records. Role creation is not isolation acceptance.
- Observe: scripts/get-desktop-status.ps1 returns project/service/state/observedAt; container health does not imply protocol or business readiness.
- Database protection: scripts/enable-desktop-database-backup.ps1 then invoke-desktop-database-backup.ps1; independent encrypted application and Temporal pgBackRest repositories; no automatic expiration. restore-desktop-database.ps1 recovers to an independent network-disabled volume; logical verification required before any promotion.
- Object protection: scripts/prepare-desktop-object-maintenance.ps1 publishes an approved independent repository and local-time downtime profile to the existing Desktop management host. Its controller creates encrypted stopped-provider snapshots, reconciles exact-provider interrupted restart intent, and refuses competing writers or unclean shutdown. scripts/invoke-desktop-object-backup.ps1 retains isolated restic restore/check and manual backup only without an automatic profile. Explicit outage and independent custody required. No cross-store atomicity or automatic promotion.
- File protection: scripts/invoke-desktop-file-backup.ps1; explicit protected restic repository, separate password file, consistent owner-approved export, independent empty restore destination.
- Temporal credential lifecycle: get-desktop-credential-health.ps1 and rotate-desktop-temporal-security.ps1; explicit coordinated restart/trust change, no plaintext fallback.
- Coolify local deployment: a Desktop-only derivative of reviewed v4.7.9 opts only the explicit management-host into the upstream named-volume daemon path translator. Separate persistent named data and backup volumes preserve Linux permissions; guarded migration retains original legacy files; an unmarked path is accepted only if it consists exclusively of known empty bind directories and no deployment is registered. deploy-desktop-coolify-probe.ps1 verifies the fixed local resource and daemon-visible read-only bind. No general tenant deployment API or inferred restart acceptance.
- Maintenance: scripts/start-desktop-stack.ps1 provisions Docker-owned scoped Temporal token renewal, database-local daily pgBackRest, optional restic file and object scheduling, ingress leaf renewal and management-host redacted monitoring. scripts/start-desktop-autonomous-operations.ps1 upgrades the existing Desktop management/maintenance components without rebuilding application providers. scripts/register-desktop-maintenance.ps1 saves protected configuration only. No Windows scheduled tasks or additional Docker socket authority. scripts/invoke-desktop-maintenance.ps1 supplies explicit operator observations; monitor/status.json records redacted qualified runtime evidence. verify-desktop-autonomous-operations.ps1 tests scoped translation, renewal and recovery/monitoring fixtures. Live due renewal, real object backup/recovery, Coolify deployment restart persistence and independent custody require owner acceptance. Missing or stale evidence is unknown, not healthy. No full operational acceptance is claimed.

Native Debian/Coolify and future Hetzner deployment retain their independent manifests and procedures. Local credentials, development certificates and backup volumes must never be reused in production. No public endpoints, paid activation or production acceptance implied.

## Machine-readable discovery and acceptance milestones

The canonical environment entry point is [infrastructure.json](infrastructure.json), validated by [infrastructure.schema.json](infrastructure.schema.json). Resolve the requested environment and follow its manifest and schema at the same repository revision. An environment marked `not-catalogued` has no machine-readable connection contract yet; never infer its settings from Desktop. The root catalogue indexes rather than duplicates the existing resource descriptors. Run `scripts/verify-infrastructure-catalogue.ps1` for offline catalogue, manifest and reference validation.

The canonical Desktop discovery contract is [desktop/contracts/infrastructure-consumer.json](desktop/contracts/infrastructure-consumer.json), with its [versioned schema](desktop/contracts/infrastructure-consumer.schema.json) and [deferred acceptance register](desktop/contracts/deferred-acceptance.json). Consumers discover resource IDs, scoped allocation commands, connection schema references, local endpoints, assigned network context and required acceptance gates. This is an environment-specific discovery manifest, not a runtime provisioning API or proof of readiness. See [development readiness](docs/DESKTOP-DEVELOPMENT-READINESS.md) for the separate infrastructure, artefact integration and complete installation milestones.
