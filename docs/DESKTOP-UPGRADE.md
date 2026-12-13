# Existing Desktop installation upgrade

Do not retire, reset, prune or recreate the entire installation. Preserve existing project, network, storage and credentials. The first executable update scope is application PostgreSQL search only; other provider transitions require separately reviewed candidates.

## Stage 0 — inventory

From a clean reviewed checkout, PowerShell 7 and Docker Desktop Linux context:

```powershell
.\scripts\update-infrastructure.ps1 -Stage Inventory
```

Outputs redacted container identities, image references and IDs, health, restart, published ports, selected running binary versions and application server/extension observations. No credential read, build, restart or provisioning. Share this output, not environment files or raw docker inspect output.

## Stage 1 — prepare

```powershell
.\scripts\update-infrastructure.ps1 -Stage Prepare -UpgradeId search-20261213
```

Builds the application PostgreSQL image and exact existing pgBackRest package derivative using separate candidate tags. Retains previous image IDs using rollback tags. Refuses unexpected database, extension, storage, incomplete backup profile or dirty checkout. PostgreSQL 18.7, BM25 1.6.1 and vector 0.8.7 form this candidate. Review actual package manifests, source pins, licences, dependencies, provenance and advisories before proceeding. If exact apt inputs are unavailable, stop and reconcile reviewed repository/snapshot inputs rather than relax version checks.

## Stage 2 — rehearse

Stop application writers, clients and search workers; suspend active application pg_cron jobs with recorded reinstatement plan. Maintain quiescence continuously until activation or abandonment. Confirm independent recovery custody and capacity for two restored copies, original data, backups, images and index rebuilds. Operator acknowledgements are not proof of physical custody or absence of every writer. Run only after approval of the backup and restore operation.

```powershell
.\scripts\update-infrastructure.ps1 -Stage Rehearse -UpgradeId search-20261213 -ConfirmWritersQuiesced -ConfirmIndependentRecoveryCopy
```

Takes a fresh encrypted full pgBackRest backup, records its set, restores to two independent network-disabled volumes with old and candidate images, and applies migrations and BM25 repair to the candidate. No live service replaced. Review both isolated copies: authoritative data, graph, queue, cron, representative search, collation versions, index plans, permissions and measured capacity. The provider probe is not full acceptance. Run approved functional/negative/recovery checks separately; do not run destructive fixtures on live data.

## Stage 3 — apply

Only after source/candidate identity, independent backup custody, exact backup set and logical comparison are reviewed. No new application writes may occur since the rehearsed backup. Rehearse under a new identifier if quiescence was lost, source or candidate changed, or evidence became stale.

```powershell
.\scripts\update-infrastructure.ps1 -Stage Apply -UpgradeId search-20261213 -ConfirmWritersQuiesced -ConfirmIndependentRecoveryCopy -ConfirmRestoreReviewed -AcceptDatabaseRestart
```

Validates source, candidate, restore and existing rendered Compose mounts and loopback/archive/preload boundaries. Persists recovery intent, retags canonical local image references, recreates only postgres-app, verifies cluster and mounts, reconciles search and checks archive operation. Temporal, Coolify, object storage, Mailpit and other projects are not restarted. No concurrent lifecycle operations or configuration changes by other operators during this window.

## Failure and recovery

Preparation/rehearsal failures preserve the running database and retain candidate/restore artefacts. If Apply fails after writing application-upgrade-pending.json, keep consumers stopped. The command attempts to stop only the application database; if that fails, isolate it manually. Docker restart policies are independent of the marker. Ordinary startup and database backup provisioning refuse the pending marker. Preserve original images, volumes, backup set and logs. Do not assume the old binary can read new catalogues or rebuilt indexes. Restore the reviewed old backup into an independent volume with the matching old image, verify contents and plan controlled cutover, matching canonical tags and archive continuity with the operator. The restore-desktop-database.ps1 -ImageId option allows recovery without retagging. Promotion is deliberately not automated. Remove the pending marker only after explicit operator reconciliation. Never delete the only original volume.

After successful application, complete approved provider, security, search, owner integration and recovery checks, verify actual host Node full ICU, restore a new candidate backup, reinstate approved cron jobs and resume consumers only after owner acceptance.

## Remaining infrastructure reconciliation

Compose project boundaries are legitimate: management control plane, application providers, support, maintenance and independent UTC witness. Preserve separate Coolify, application and Temporal PostgreSQL instances. Redis is a Coolify management dependency only; Valkey is the preferred permissive evaluation candidate, not a proven management replacement. Support for Valkey as a managed application database is not proof of control-plane queue/session/realtime compatibility. Rehearse control-plane backup, Redis data migration and Coolify lifecycle before replacement.

The production manifest remains incomplete. The shared application runtime policy in hosting/application-runtime.json is enforced by the staged updater, Desktop startup and both hosting manifest checkers; standalone Compose definitions are retained for Coolify raw import. The inactive production backup overlay uses the same application pgBackRest derivative, archive command and independent repository contract, with separately provisioned Linux secrets and storage. Use this common runtime policy and existing authenticated Temporal, backup, maintenance and ingress contracts when adding production equivalents. Temporal server replacement requires controlled schema migration, role lifecycle, supported PostgreSQL compatibility and authenticated recovery; never apply auto-setup changes against an existing cluster. Retain isolated JWKS. CoreDNS, Mailpit and synthetic site are local acceptance facilities; move the site to on-demand only after replacing its ingress acceptance dependency. Do not enable two ingress proxies. Decide proxy ownership and prove restrictions, TLS and route continuity. Review lean portable maintenance runtimes while retaining credential/failure isolation. Native Hetzner time, DNS, S3 and external transactional email are intentional provider substitutions. See [email activation](EMAIL-PROVIDERS.md).

No build, test, backup, restore or deployment was executed in authoring this candidate. Begin with Inventory; subsequent stages require separate authorisation and evidence.
