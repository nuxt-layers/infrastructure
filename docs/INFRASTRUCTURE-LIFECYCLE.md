# Infrastructure lifecycle

The public commands are Desktop-specific. Native Linux deployment uses separately reviewed environment procedures. A clean installation is not an upgrade or a production acceptance. All commands require the local Docker Desktop Linux engine, except the deliberately offline shutdown observation.

| Command | Boundary |
|---|---|
| install-infrastructure.ps1 | Prepare immutable inputs and uniquely tagged images, assess the prepared candidate, then explicitly install into a clean installation boundary |
| update-infrastructure.ps1 | Inventory, reconcile existing pinned configuration, or stage/rehearse/apply an application database upgrade |
| get-infrastructure-status.ps1 | Read-only redacted inventory, expected-service observations, recovery configuration and qualified UTC state |
| verify-infrastructure.ps1 | Explicitly authorised provider and operational acceptance scopes |
| backup-infrastructure.ps1 | Explicitly authorised scoped database, file and object operations |
| restore-infrastructure.ps1 | Isolated recovery, never automatic promotion |

## Prepare before retirement

Run in elevated PowerShell from the reviewed, clean infrastructure checkout:

    .\scripts\install-infrastructure.ps1 -Stage Prepare

Preparation first checks tracked PowerShell syntax, infrastructure contracts and the complete rendered Compose service, network and loopback-port configuration using temporary synthetic values before downloading or building. Preparation may download dependencies, pull reviewed immutable manifests and build seven platform candidate images (including the patched common PostgreSQL 18 base and the ontology runtime) and thirteen patched provider derivatives (including the three administration UIs). New builds request SBOM and minimum provenance attestations and retain BuildKit metadata; the active Docker Desktop image store must support attestations. Do not switch image stores while an installation exists without a separately reviewed migration. It does not stop, remove, recreate or retag running installation resources. The resulting JSON plan binds the repository revision, source-lock and runtime-lock hashes, candidate image IDs, Jena archive and pgBackRest version. Review actual package/build evidence, licences, image availability, vulnerability findings and compatibility before authorising installation. Retain the prepared plan, both image locks, build metadata, assessment reports and images outside the disposable installation. A local Docker image ID is not a registry publication digest.

Interrupted preparation at the same revision validates the source lock, Jena archive, pgBackRest version, completed candidate identities and build metadata before reusing candidates. An uncheckpointed build is retried; prior metadata is retained. A new repository revision normally requires a new preparation. The bounded administration-image repair of revision a4f80b1194e3b23ca44091fd372653ad629c7889 supports `-ReusePreparedPlan` to import unchanged, exact local images and original build metadata into the new generation after checking permitted source changes, dependency locks and evidence. Only the three affected provider derivatives rebuild. The subsequent Valkey Admin correction also imports completed pgAdmin and Temporal UI build checkpoints from the exact interrupted revision a70cc3096cd09b7c67fe492af4fd79764bfbe895 when their input hashes, unchanged recipes, image identities and build metadata match. These newly repaired images still require security assessment; only Valkey Admin needs a new build when both checkpoints are available. Valkey Admin retains the upstream lockfile as the starting point, resolves the three shipped production workspaces using pinned npm 11.21.2 during the build, installs the resulting lock with npm ci and verifies the actual fixed dependency versions and complete production dependency tree. The Node 22 runtime is unchanged and package-management tools are removed before assessment. Supply `-ReuseAssessment` with the previous `summary.json` to retain unchanged image evidence when the original plan, scanner version, image identity, report hashes and original 24-hour assessment window match. Blocked runtime images are always reassessed; expired evidence triggers a fresh scan of already prepared images, not a rebuild. No finding is waived and the original assessment age is preserved. Preparation retains the plan before assessing it. Scout writes timestamped local evidence, including fixable critical/high details, full SARIF findings, SPDX inventories and image identities. Findings or scanner errors block preparation and the installer. Reassess an existing plan without pulling or building:

    .\scripts\install-infrastructure.ps1 -Stage Assess -PreparedPlan '<existing prepared.json>'

Scout displays per-image and per-operation progress, with a default ten-minute timeout per invocation. An interrupted assessment can be resumed with `-Stage Assess -ResumeAssessment '<incomplete report directory>'`; its plan hash, scanner version, image identities, report hashes and 24-hour start window must still match. Completed assessments are never resumed; obtain a fresh report instead. A successful scan is not security acceptance. Review the remaining CVEs, source licences, provenance retention, and privileged execution. New prepared plans include the ontology derivative, patched PostgreSQL 18 base and immutable management-host base. The original PostgreSQL, Coolify, Java and Debian bases, Go and Node builders, and provider derivative bases are assessed as build sources, not directly executed runtime images. Provider derivatives are identified by exact local image IDs in a separate runtime lock; registry references for unchanged providers remain digest-pinned. The maintenance source is Ubuntu 24.04, not the .NET SDK. All source findings still require explicit review; a vulnerable runtime image cannot pass. Earlier plans lack these inputs; they are suitable only for historical vulnerability assessment. Confirm full runtime closure before acceptance. The destructive retirement and clean installation commands require the exact prepared plan, a complete successful security assessment no more than 24 hours old and explicit operator security review acceptance. The gate checks current image identities, plan and lock hashes, image coverage, finding status and retained report hashes. It does not independently establish licence compliance, runtime isolation, provenance authenticity or risk treatment. Do not retire or install until these gaps and the security review have been resolved.

For the disposable installation observed 13 December 2026, retain the independent UTC publisher/witness and Windows settings. Retain all source repositories, unrelated Docker resources, reviewed dependency cache, independent repositories and recovery keys. Existing archive volumes are not independent recovery custody. Confirm that all old test data may be destroyed; export anything that must survive first.

Preview only:

    .\scripts\retire-desktop-installation.ps1 -DestroyDisposableInstallation -WhatIf

Inspect the selected resources and resolve any foreign mounts, active tasks, recovery dependencies or interrupted operations. Only after full security review and explicit owner destruction approval repeat without WhatIf, supplying -PreparedPlan, -SecurityAssessment (the reviewed summary.json) and -AcceptSecurityReview. This switch acknowledges the reviewed residual CVEs, licences, provenance, privileged execution and complete runtime coverage; it is not permission to waive the automated findings gate. Do not use Docker system prune. Do not erase the independent UTC installation. No retirement is implied by Prepare.

## Install after approved retirement

Choose two separate existing empty protected directories outside LOCALAPPDATA/NuxtLayers, on independently held storage where possible: one for database repositories and one for the database recovery keys. Use new repositories per installation. Verify the real physical failure domains, access control and key custody; directory separation alone is insufficient.

    .\scripts\install-infrastructure.ps1 -Stage Install -DatabaseBackupRoot '<approved empty directory>' -RecoveryKeyDirectory '<approved separate empty directory>' -ConfirmIndependentRecoveryCustody -AcceptReviewedDependencies -AcceptLocalResidualRisk -AcceptManagementAuthority -AcceptDatabaseRestart -SecurityAssessment '<reviewed summary.json>' -AcceptSecurityReview

Do not copy this command with placeholder paths unchanged. Retirement and installation validate the same reviewed assessment against the exact local image IDs and evidence hashes, within its 24-hour freshness window. Installation does not automatically repeat the full security scan or rebuild the candidates. If the report expires or the candidate changes, explicitly reassess; do not waive the gate. The command refuses pre-existing installation resources and binds the preparation to the exact checkout. It generates fresh configuration and credentials, and retains earlier local image identities. Independent database key copies are created without overwrite and verified before initial backup. Protect them separately from data. An interrupted installation leaves evidence and an intent marker; do not blindly rerun, delete the marker or remove data. Reconcile the actual stage and dependencies first.

Complete Coolify onboarding and verified SSH registration using the existing documented procedure. File and object backup profiles require separately approved independent repositories and password files, a consistent file export and an agreed object downtime window. The Install stage accepts FileSourceDirectory, FileRepositoryDirectory and FilePasswordFile together, and ObjectRepositoryDirectory, ObjectPasswordFile, AcceptObjectDowntime and optional ObjectBackupHour for an approved object profile. Supply these during installation when the required custody, initialisation and source prerequisites are satisfied; otherwise use the specialist procedures in DESKTOP-QUICKSTART.md and the backup guides, then reconcile the installed stack. Do not copy live credentials or data into this disposable installation.

## Development backup retention

The fresh-install default is defined in [desktop/backup-retention.json](../desktop/backup-retention.json). Preparation and retirement do not activate it. The installer copies it into protected installation state when creating the independent database backup repositories. Previously provisioned installations without that profile and production remain non-expiring unless separately reviewed.

| Resource | Retention | Minimum |
|---|---:|---:|
| Application database | 14 days | Two successful full backups |
| Temporal database | 14 days | Two successful full backups |
| Object snapshots | 14 days | Two snapshots per path group |
| File snapshots | 30 days | Two snapshots per path group |
| Recovery keys | No automatic expiry | All required keys |

Database expiry runs after a successful backup, using pgBackRest's native time-based expiry and dependent WAL/backup handling. Unconditional native `expire-auto` remains disabled deliberately: the wrapper first requires at least the configured minimum of successful full backups inside the retention window, with a conservative one-hour margin. If that evidence is missing, expiry is deferred. Actual retained history can exceed the target; this is not a size quota. File and object maintenance use restic's tagged snapshot policy, relative to the latest snapshot, retaining the minimum and the `protected` tag before pruning unreferenced repository data. Only explicitly configured dedicated repositories are eligible. Never use a shared or existing unrelated repository for a fresh profile.

A repository-wide `.nuxt-layers-retention-hold` marker suspends expiry, not backups. Apply it before an operation requiring a hold, after confirming no expiry is running. Database restore and expiry mutually exclude each other through a repository guard. An interrupted restore keeps its guard; reconcile the isolated restore and repository before removing the empty guard. Independent/external restores must use offline or separately retained repositories with no concurrent mutations. Restic restores use provider locks, which require writable repository lock storage but do not alter snapshot contents. Never remove provider locks or recovery holds automatically. Keep separately retained copies and keys outside the managed expiry boundary for longer-term protection.

Retention failures are reported as degraded maintenance, not successful expiry. No arbitrary filesystem deletion, drive cleanup, key expiry or business-data retention is implemented. Files and object schedules still require separate repository/password/source or downtime configuration. For this development installation, use dedicated empty directories on D:; same-drive backup is not protection against drive loss.

Change retention through a reviewed policy revision and controlled reconciliation before applying it to an existing installation. Validate native expiry plans, minimum recovery points, holds, failure paths and independent restoration using disposable repositories before treating automatic expiry as operationally accepted. Production retention remains a separate decision.

## Observe, protect and accept

    .\scripts\get-infrastructure-status.ps1
    .\scripts\verify-infrastructure.ps1 -Scope Provider -AcceptVerification
    .\scripts\backup-infrastructure.ps1 -Scope Databases -Operation Backup -AcceptBackup
    .\scripts\restore-infrastructure.ps1 -Scope Application -RestoreId acceptance-app -AcceptRestore
    .\scripts\restore-infrastructure.ps1 -Scope Temporal -RestoreId acceptance-temporal -AcceptRestore

The database backup command supports full/diff/incr, Check and Info; restore supports an exact BackupSet. Independent database recovery after retirement additionally requires RecoveryRepository, RecoveryPasswordFile, BackupSet and matching local ImageId. Never concurrently mutate a repository under independent recovery. Retain exact images and dependency evidence separately from the disposable state. File and object recovery targets are isolated; no cross-provider atomic backup or automatic promotion.

Verification scopes include Provider, Maintenance, Autonomous, Certificates, Capture, VerifyStopped, VerifyRestarted, UTC and Full. Inspect each scope's requirements before authorisation; capture and restart observations are ordered operations. Full reports outstanding owner acceptance unless RequireComplete is supplied, in which case unresolved gates fail. A passing provider probe is not evidence of backup recoverability, isolation, ingress trust, workflow replay, control-plane queues, artefact integration or production readiness.

Update Inventory and Status remain available without authorising mutation. Reconcile requires AcceptReconciliation, AcceptLocalResidualRisk and AcceptManagementAuthority and uses the existing installed lock; it is not a cross-version upgrade. The application database migration stages remain in DESKTOP-UPGRADE.md. Existing Temporal, Coolify, Valkey and other provider upgrades require separately rehearsed transition and rollback plans. Fresh release selection never silently upgrades an installed service.

### Cloudflared applicability

The only approved runtime applicability determination is CVE-2020-24356 for the exact upstream cloudflared 2026.12.0 Linux binary in the prepared Coolify derivative. See `desktop/security/cloudflared-applicability.json` and `docs/DESKTOP-SECURITY-REMEDIATION.md`. The original scan remains unfiltered; a sole matching finding can become `reviewed-not-affected` only after binary and platform-manifest verification and a successful separate OpenVEX-aware scan. Retirement and installation verify the retained evidence again. Any other unresolved fixable critical/high finding remains blocking. No approval to retire or install is implied.
