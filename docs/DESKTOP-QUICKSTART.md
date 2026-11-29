# Full Docker Desktop development stack

This is the everyday Windows backend, independently of native Debian/Coolify and future Hetzner. It uses the Docker Desktop Linux engine only. Do not start the native Debian stack concurrently, modify its installation, share credentials/volumes or activate public infrastructure.

## Retire the superseded disposable installation

For the owner-approved clean-install replacement only, use elevated native PowerShell 7. No backup or migration of disposable development state is required. First remove the legacy Windows tasks, even with Docker Desktop stopped:

    .\scripts\retire-desktop-installation.ps1 -TasksOnly

Then start Docker Desktop, select `desktop-linux`, and preview the destructive retirement:

    .\scripts\retire-desktop-installation.ps1 -DestroyDisposableInstallation -WhatIf

The preview checks the local engine, project labels, protected state directories, separately configured recovery paths, and the Coolify daemon directory's ownership marker or empty known bind-directory scaffold (using a transient read-only inspection container). If the plan is correct, repeat without `-WhatIf` and approve the confirmation. If the saved image lock is unavailable, supply `-ImageLock <reviewed-lock>`. The retirement command refuses running legacy tasks and foreign containers that use the selected Docker resources. It removes only the three named Desktop projects, labelled synthetic probe containers, verified Desktop Coolify daemon data, and the known generated local state directories. It preserves external recovery repositories, reviewed dependency cache, unrelated containers and images, Windows security settings and native Debian/Coolify. An unmarked directory is accepted only if it is empty or contains exclusively empty, non-symlink applications, backups, databases, images, services and ssh directories. Unexpected or non-empty unmarked entries are refused. Any non-target deployment, residual network or unexpected path requires explicit reconciliation; never use Docker system prune for this operation.

Do not reprovision with the legacy commands below while the Docker-owned maintenance replacement is pending: they would recreate the Windows scheduled tasks. This retirement procedure does not implement or accept the replacement runtime.

## One-time provisioning

Run `./scripts/prepare-desktop-dependencies.ps1` to acquire the Apache Jena 6.3.0 archive, verify its repository-pinned Apache SHA-512, resolve the selected image tags to immutable digests and report the exact pgBackRest package version. The selected tags are an implementation candidate, not runtime acceptance; the command refuses unavailable tags and conflicting existing locks. The PostgreSQL 15 and Redis 7 Alpine streams are resolved once to immutable digests. Optional processing images remain separately reviewed inputs. The command does not start services or alter existing data.

Start Docker Desktop and use elevated PowerShell 7. Copy desktop/images.example.json to a protected local location, record reviewed immutable digest references and the Apache Jena distribution SHA-512, and obtain the matching archive. The optional resolve-desktop-image-lock.ps1 resolves reviewed versioned image references to immutable registry digests. Image selections and exact pgBackRest package compatibility are owner acceptance inputs, not guessed values. Preserve a separately recoverable copy of existing data and configuration before approving database recreation.

    docker context use desktop-linux
    .\scripts\start-desktop-stack.ps1 -ImageLock <reviewed-lock> -PgBackRestVersion <reviewed-package-version> -JenaArchive <verified-archive> -AcceptLocalResidualRisk -AcceptManagementAuthority -AcceptDatabaseRestart

If migrating from the former self-signed fixture, add -AcceptIngressTrustChange. The new local CA is explicitly trusted by consumers, never installed in the Windows system trust store.

Coolify administrator onboarding and token creation are explicit security decisions. Once local onboarding is done, register the management host using the verified SSH fingerprint printed during startup:

    .\scripts\register-desktop-coolify-host.ps1 -ApiToken (Read-Host -AsSecureString) -ExpectedHostFingerprint SHA256:<fingerprint> -AcceptManagementAuthority

The registration script requests validation without installation or automatic proxy start. Confirm actual validation and keep the Coolify proxy disabled; Traefik is the independent local ingress. Run the fixed loopback deployment probe:

    .\scripts\deploy-desktop-coolify-probe.ps1 -ApiToken (Read-Host -AsSecureString) -AcceptManagementAuthority

The management data path must be visible to the Desktop daemon and survive restart. Existing non-empty legacy management volumes require explicit reconciliation; the bootstrap never deletes or silently replaces them.

Prepare an independently held restic repository and an owner-approved consistent export. Use invoke-desktop-file-backup.ps1 -Operation Initialise once, then rerun start-desktop-stack.ps1 with -FileSourceDirectory, -FileRepositoryDirectory and -FilePasswordFile to schedule file backups. For consistent object-provider protection, configure -ObjectRepositoryDirectory, -ObjectPasswordFile and -AcceptObjectDowntime; see [object recovery](DESKTOP-OBJECT-RECOVERY.md). The cold snapshot stops SeaweedFS in the approved window. No live-volume dump or automatic promotion.

## Everyday use

Start Docker Desktop. The provisioned containers are persistent and restart unless stopped. Ontology is an on-demand prepared local runtime, not an always-running network service. Separate logged-on operator tasks refresh Temporal tokens and recover interrupted object-service restart intents every 10 minutes, and observe services, renew local ingress leaves and run configured backups every 15 minutes. Long backups cannot monopolise token renewal. Existing services start without another provisioning command. A manually stopped/missing service requires explicit reconciliation; do not delete volumes. Certificate authority rotation, database image upgrades and changed configuration require controlled operation.

    .\scripts\verify-desktop-stack.ps1

Optional independent database restoration drill: add -RestoreDrill. Optional full restic integrity checks: add -CheckFileRepository and -CheckObjectRepository. These are owner-executed, not previously run by the assistant.

### Upgrade existing maintenance tasks without reprovisioning

From the existing infrastructure checkout, in elevated native PowerShell 7 as the same operator:

    .\scripts\register-desktop-maintenance.ps1 -UpdateLaunchOnly

The command replaces only the two existing task actions with the installed native PowerShell 7 executable and its supported `-WindowStyle Hidden` option. It migrates the former unsigned launcher action as well as the original direct action, and preserves credentials, backup configuration, principals, triggers and settings. A running task must finish before migration. An unexpected task action is refused. No locally compiled executable is required; keep Smart App Control and all other application-control policies enabled. The obsolete local launcher file is not executed or automatically deleted.

Owner acceptance: inspect both task actions and principals with Get-ScheduledTask, confirm the installed PowerShell path, hidden window argument and unchanged Interactive/Limited principal. Observe a normal 10-minute credential cycle and 15-minute general maintenance cycle. Check Get-ScheduledTaskInfo, Task Scheduler Operational events and Code Integrity events for actual execution results, and check protected status/credential health. A momentary console flash remains possible before PowerShell applies its window style; successful maintenance takes priority. No container restart or full provisioning is needed.

## Local consumers

See [public connection contract](../CONTRACT.md), [consumers](DESKTOP-CONSUMERS.md), [authenticated Temporal](DESKTOP-TEMPORAL.md), [integration](DESKTOP-INTEGRATION.md), [backup](DESKTOP-BACKUP.md) and [ingress](DESKTOP-SUPPORT.md). Allocate credentials only for an artefact that needs them; never distribute bootstrap or control-plane credentials. The maintenance task stores redacted observations in %LOCALAPPDATA%\NuxtLayers\operations\status.json. No synthetic result establishes production readiness or business correctness.

Follow [owner acceptance](DESKTOP-OWNER-ACCEPTANCE.md) for the end-to-end execution and restart evidence. No accepted runtime result is inferred from the committed code.

Optional [processing tools](DESKTOP-OPTIONAL-PROCESSING.md) and protocol monitoring are retained. For independent database repository custody, supply `-DatabaseBackupRoot <existing-protected-directory>` on first provisioning. Older recovery and Temporal profiles are refused pending explicit migration; preserve existing data, certificates, keys, repository files and scheduled-task configuration.
