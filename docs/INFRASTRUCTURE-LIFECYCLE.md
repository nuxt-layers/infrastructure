# Infrastructure lifecycle

The public commands are Desktop-specific. Native Linux deployment uses separately reviewed environment procedures. A clean installation is not an upgrade or a production acceptance. All commands require the local Docker Desktop Linux engine, except the deliberately offline shutdown observation.

| Command | Boundary |
|---|---|
| install-infrastructure.ps1 | Prepare immutable inputs and uniquely tagged images, then explicitly install into a clean installation boundary |
| update-infrastructure.ps1 | Inventory, reconcile existing pinned configuration, or stage/rehearse/apply an application database upgrade |
| get-infrastructure-status.ps1 | Read-only redacted inventory, expected-service observations, recovery configuration and qualified UTC state |
| verify-infrastructure.ps1 | Explicitly authorised provider and operational acceptance scopes |
| backup-infrastructure.ps1 | Explicitly authorised scoped database, file and object operations |
| restore-infrastructure.ps1 | Isolated recovery, never automatic promotion |

## Prepare before retirement

Run in elevated PowerShell from the reviewed, clean infrastructure checkout:

    .\scripts\install-infrastructure.ps1 -Stage Prepare

Preparation may download dependencies, pull reviewed immutable manifests and build five candidate images. It does not stop, remove, recreate or retag running installation resources. The resulting JSON plan binds the repository revision, image-lock hash, candidate image IDs, Jena archive and pgBackRest version. Review actual package/build evidence, licences, image availability, vulnerability findings and compatibility before authorising installation. Retain the prepared plan, image lock and images outside the disposable installation. A local Docker image ID is not a registry publication digest.

For the disposable installation observed 13 December 2026, retain the independent UTC publisher/witness and Windows settings. Retain all source repositories, unrelated Docker resources, reviewed dependency cache, independent repositories and recovery keys. Existing archive volumes are not independent recovery custody. Confirm that all old test data may be destroyed; export anything that must survive first.

Preview only:

    .\scripts\retire-desktop-installation.ps1 -DestroyDisposableInstallation -WhatIf

Inspect the selected resources and resolve any foreign mounts, active tasks, recovery dependencies or interrupted operations. Only after explicit owner destruction approval repeat without WhatIf. Do not use Docker system prune. Do not erase the independent UTC installation. No retirement is implied by Prepare.

## Install after approved retirement

Choose two separate existing empty protected directories outside LOCALAPPDATA/NuxtLayers, on independently held storage where possible: one for database repositories and one for the database recovery keys. Use new repositories per installation. Verify the real physical failure domains, access control and key custody; directory separation alone is insufficient.

    .\scripts\install-infrastructure.ps1 -Stage Install -DatabaseBackupRoot '<approved empty directory>' -RecoveryKeyDirectory '<approved separate empty directory>' -ConfirmIndependentRecoveryCustody -AcceptReviewedDependencies -AcceptLocalResidualRisk -AcceptManagementAuthority -AcceptDatabaseRestart

Do not copy this command with placeholder paths unchanged. The command refuses pre-existing installation resources and binds the preparation to the exact checkout. It generates fresh configuration and credentials, and retains earlier local image identities. Independent database key copies are created without overwrite and verified before initial backup. Protect them separately from data. An interrupted installation leaves evidence and an intent marker; do not blindly rerun, delete the marker or remove data. Reconcile the actual stage and dependencies first.

Complete Coolify onboarding and verified SSH registration using the existing documented procedure. File and object backup profiles require separately approved independent repositories and password files, a consistent file export and an agreed object downtime window. Configure and initialise them using the specialist procedures in DESKTOP-QUICKSTART.md and the backup guides, then reconcile the installed stack. Do not copy live credentials or data into this disposable installation.

## Observe, protect and accept

    .\scripts\get-infrastructure-status.ps1
    .\scripts\verify-infrastructure.ps1 -Scope Provider -AcceptVerification
    .\scripts\backup-infrastructure.ps1 -Scope Databases -Operation Backup -AcceptBackup
    .\scripts\restore-infrastructure.ps1 -Scope Application -RestoreId acceptance-app -AcceptRestore
    .\scripts\restore-infrastructure.ps1 -Scope Temporal -RestoreId acceptance-temporal -AcceptRestore

The database backup command supports full/diff/incr, Check and Info; restore supports an exact BackupSet. Independent database recovery after retirement additionally requires RecoveryRepository, RecoveryPasswordFile, BackupSet and matching local ImageId. Never concurrently mutate a repository under independent recovery. Retain exact images and dependency evidence separately from the disposable state. File and object recovery targets are isolated; no cross-provider atomic backup or automatic promotion.

Verification scopes include Provider, Maintenance, Autonomous, Certificates, Capture, VerifyStopped, VerifyRestarted, UTC and Full. Inspect each scope's requirements before authorisation; capture and restart observations are ordered operations. Full reports outstanding owner acceptance unless RequireComplete is supplied, in which case unresolved gates fail. A passing provider probe is not evidence of backup recoverability, isolation, ingress trust, workflow replay, control-plane queues, artefact integration or production readiness.

Update Inventory and Status remain available without authorising mutation. Reconcile requires AcceptReconciliation, AcceptLocalResidualRisk and AcceptManagementAuthority and uses the existing installed lock; it is not a cross-version upgrade. The application database migration stages remain in DESKTOP-UPGRADE.md. Existing Temporal, Coolify, Valkey and other provider upgrades require separately rehearsed transition and rollback plans. Fresh release selection never silently upgrades an installed service.
