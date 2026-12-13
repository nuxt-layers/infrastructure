# Full Docker Desktop development stack

**New clean installations:** use [the consolidated infrastructure lifecycle](INFRASTRUCTURE-LIFECYCLE.md). Prepare and review all candidate images before retirement. The specialist commands below describe existing installation reconciliation and individual provider operations; do not use them to bypass fresh-install preparation or independent recovery custody.

This is the everyday Windows backend, independently of native Debian/Coolify and future Hetzner. It uses the Docker Desktop Linux engine only. Do not start the native Debian stack concurrently, modify its installation, share credentials/volumes or activate public infrastructure.

## Retire the superseded disposable installation

For the owner-approved clean-install replacement only, use elevated native PowerShell 7. No migration of disposable test state is intended; preserve any required data and independent recovery keys before removal. First remove the legacy Windows tasks, even with Docker Desktop stopped:

    .\scripts\retire-desktop-installation.ps1 -TasksOnly

Then start Docker Desktop, select `desktop-linux`, and preview the destructive retirement:

    .\scripts\retire-desktop-installation.ps1 -DestroyDisposableInstallation -WhatIf

The preview checks the local engine, project labels, protected state directories, separately configured recovery paths, and the Coolify daemon directory's ownership marker or empty known bind-directory scaffold (using a transient read-only inspection container). If the plan is correct, repeat without `-WhatIf` and approve the confirmation. If the saved image lock is unavailable, supply `-ImageLock <reviewed-lock>`. The retirement command refuses running legacy tasks and foreign containers that use the selected Docker resources. It removes only the three named Desktop projects, labelled synthetic probe containers, verified Desktop Coolify daemon data, and the known generated local state directories. It preserves external recovery repositories, reviewed dependency cache, unrelated containers and images, Windows security settings and native Debian/Coolify. An unmarked directory is accepted only if it is empty or contains exclusively empty, non-symlink applications, backups, databases, images, services and ssh directories. Unexpected or non-empty unmarked entries are refused. Any non-target deployment, residual network or unexpected path requires explicit reconciliation; never use Docker system prune for this operation.

Use the development baseline below after retirement. The provisioning command now refuses legacy maintenance tasks and never creates new ones.

## One-time provisioning

Run `./scripts/prepare-desktop-dependencies.ps1` to acquire the Apache Jena 6.3.0 archive, verify its repository-pinned Apache SHA-512, resolve the selected image tags to immutable digests and report the exact pgBackRest package version. The selected tags are an implementation candidate, not runtime acceptance; the command refuses unavailable tags and conflicting existing locks. The PostgreSQL 15 and Redis 7 Alpine streams are resolved once to immutable digests. Optional processing images remain separately reviewed inputs. The command does not start services or alter existing data.

Start Docker Desktop and use elevated PowerShell 7. For the reviewed local dependency cache, the shortest clean installation is:

    docker context use desktop-linux
    $dependencies = .\scripts\prepare-desktop-dependencies.ps1
    .\scripts\start-desktop-stack.ps1 -ImageLock $dependencies.ImageLock -PgBackRestVersion $dependencies.PgBackRestVersion -JenaArchive $dependencies.JenaArchive -AcceptLocalResidualRisk -AcceptManagementAuthority -AcceptDatabaseRestart

This builds/pulls only the infrastructure stack and uses the retained reviewed dependency lock. The token worker separately resolves the official Microsoft .NET SDK 10.0 development stream to an immutable image digest on first use; this image includes PowerShell and is a local-development candidate, not a production approval. Do not globally prune images, containers, caches or volumes.

For manual dependency selection, copy desktop/images.example.json to a protected local location, record reviewed immutable digest references and the Apache Jena distribution SHA-512, and obtain the matching archive. The optional resolve-desktop-image-lock.ps1 resolves reviewed versioned image references to immutable registry digests. Image selections and exact pgBackRest package compatibility are owner acceptance inputs, not guessed values. Preserve a separately recoverable copy of existing data and configuration before approving database recreation.

    docker context use desktop-linux
    .\scripts\start-desktop-stack.ps1 -ImageLock <reviewed-lock> -PgBackRestVersion <reviewed-package-version> -JenaArchive <verified-archive> -AcceptLocalResidualRisk -AcceptManagementAuthority -AcceptDatabaseRestart

If migrating from the former self-signed fixture, add -AcceptIngressTrustChange. The new local CA is explicitly trusted by consumers, never installed in the Windows system trust store.

Coolify administrator onboarding and token creation are explicit security decisions. Once local onboarding is done, register the management host using the verified SSH fingerprint printed during startup:

    .\scripts\register-desktop-coolify-host.ps1 -ApiToken (Read-Host -AsSecureString) -ExpectedHostFingerprint SHA256:<fingerprint> -AcceptManagementAuthority

The registration script requests validation without installation or automatic proxy start. Confirm actual validation and keep the Coolify proxy disabled; Traefik is the independent local ingress. Run the fixed loopback deployment probe:

    .\scripts\deploy-desktop-coolify-probe.ps1 -ApiToken (Read-Host -AsSecureString) -AcceptManagementAuthority

The Desktop-only Coolify derivative opts the exact management-host server into the pinned upstream v4.7.9 named-volume translation helper, retaining production application mode. Management data and backups use distinct named volumes; the daemon-visible paths are independently checked before provisioning. Existing legacy daemon-path files are copied only with explicit migration approval, valid ownership evidence (or a verified empty known scaffold requiring no file copy) and no registered deployment; the original files, management database, Redis and SSH identity are retained. Unexpected storage, a missing marker with non-empty or unidentified legacy data, or an unsupported daemon bind path blocks migration rather than fabricating data.

Prepare an independently held restic repository and an owner-approved consistent export. Use invoke-desktop-file-backup.ps1 -Operation Initialise once, then rerun start-desktop-stack.ps1 with -FileSourceDirectory, -FileRepositoryDirectory and -FilePasswordFile to schedule file backups. For consistent object-provider protection, configure -ObjectRepositoryDirectory, -ObjectPasswordFile and -AcceptObjectDowntime; see [object recovery](DESKTOP-OBJECT-RECOVERY.md). The cold snapshot stops SeaweedFS in the approved window. No live-volume dump or automatic promotion.

## Everyday use

Start Docker Desktop. The persistent provider containers and maintenance workers restart unless explicitly stopped. Quit Docker Desktop (not just close the GUI) to stop the engine and all recurring infrastructure processes. Ontology remains an on-demand isolated invocation. No Windows maintenance tasks are registered. Use:

    .\scripts\get-desktop-status.ps1
    .\scripts\verify-development.ps1
    .\scripts\verify-desktop-support.ps1

The token worker is network-disabled, has no Docker socket, and renews scoped consumer JWTs every ten minutes. It mounts only the JWT signer files (not the CA signing key), the protected consumer directory, the two worker scripts and its status directory. Because it sees the consumer directory, this is a privileged local infrastructure workload, not a consumer workload. Explicit rotation must remove the scoped worker before replacing JWT keys, then restart it after successful rotation:

    docker rm -f nuxt-layers-desktop-temporal-maintenance
    .\scripts\rotate-desktop-temporal-security.ps1 -AcceptTemporalRestart
    .\scripts\start-desktop-token-maintenance.ps1

Use the authority rotation option only with separate explicit trust-change approval. The PostgreSQL backup images schedule full pgBackRest backups daily after the initial operator backup; the two database identities and repositories remain separate. Configured file backups use a dedicated network-disabled restic worker. Runtime evidence for each worker is still required. The manual status and maintenance command isolates failures and records redacted observations:

    .\scripts\invoke-desktop-maintenance.ps1 -Configuration (Join-Path $env:LOCALAPPDATA 'NuxtLayers/operations/maintenance.json')

**Autonomous operations upgrade of an existing installation:** use elevated PowerShell 7 with Docker Desktop running:

    .\scripts\start-desktop-autonomous-operations.ps1 -AcceptManagementAuthority -AcceptManagementStorageMigration
    .\scripts\verify-desktop-autonomous-operations.ps1 -Verbose

This rebuilds only the management-host and pinned Coolify derivative, migrates the known legacy storage without deleting it, and starts the network-disabled ingress leaf renewal worker. The existing application/Temporal PostgreSQL, Temporal, SeaweedFS, Mailpit, proxy, DNS and token worker remain in place. A missing legacy ownership marker is accepted only when the legacy path contains no files, links or unknown directories and has no registered deployment. The known empty scaffold is left untouched; fresh named volumes are initialised. If migration refuses unexpected legacy data or an existing deployment, stop and reconcile the original files before continuing; do not retire the installation. No new Docker socket consumer or Windows scheduled task is created.

The ingress worker renews due leaves every 15 minutes without replacing the CA or route revision, using a shared exclusive writer guard. It reconciles its own interrupted guard after restart, but host/unowned guards require operator reconciliation. A desired-file update is not proof Traefik has loaded it. The existing management host runs the optional object snapshot controller and redacted operational monitor once per minute. The object controller requires an independently held initialized restic repository, separately held password and approved local-time outage; it reconciles its durable exact-provider restart intent before scheduling another snapshot. It refuses foreign volumes or an unclean stop. Without a profile, it reports not-configured and does not interrupt SeaweedFS. See [object recovery](DESKTOP-OBJECT-RECOVERY.md).

Read protected operational evidence in %LOCALAPPDATA%\NuxtLayers\operations\monitor\status.json. The monitor does not expose a public API or certify protocol readiness. The focused verifier adds isolated due leaf renewal, simulated object restart-intent refusal/recovery and monitoring freshness tests, plus actual daemon path and scoped Coolify helper checks. It does not repeat the earlier successful token/database/restic fixtures. Real scheduled object snapshot, independent restoration, live due-leaf hot reload and registered deployment restart persistence are separate acceptance gates.

Do not depend on this installation for irreplaceable data or production before full operational acceptance. Optional independent database restoration drill: add -RestoreDrill to the full-stack verifier. Optional restic integrity checks: add -CheckFileRepository and -CheckObjectRepository.

## Maintenance acceptance

With the installed Docker Desktop backend running, execute:

    .\scripts\verify-desktop-maintenance.ps1

The default checks live worker confinement, fresh redacted observations, Temporal certificate health and encrypted pgBackRest repositories, then exercises the installed token and both database backup images and reviewed restic image in disposable network-disabled fixture containers. The fixtures use synthetic credentials/data and temporary filesystems only. The restic fixture may pull the reviewed digest if absent; the installed token/database images are reused by ID. No live backup timestamp, credential, database, network, volume, Windows task or unrelated workload is removed or reset. Live pgBackRest checks may exercise WAL archiving. Fixtures are labelled nuxt-layers.scope=maintenance-acceptance and removed by Docker on exit.

The accelerated fixtures exercise repeated worker starts, scoped token signatures/claims and invalid-manifest rejection, real scheduled full backups and synthetic logical restoration, restic duplicate suppression, integrity and byte restoration. Only disposable success markers are aged to trigger the due-backup branch; no system clock changes or live schedule overrides. Continuous polling cadence, live server-side token authorisation, live scheduled backup evidence, independent repository custody and PITR are separate acceptance gates.

    .\scripts\verify-desktop-maintenance.ps1 -ObservationsOnly
    .\scripts\verify-desktop-maintenance.ps1 -Verbose

The first command skips fixtures; the second enables isolated synthetic fixture diagnostics. PASS means the specified check produced evidence, FAIL causes a terminating error, and UNKNOWN is an unverified or unavailable gate. Add -RequireComplete to reject UNKNOWN as well. No successful fixture run establishes full operational acceptance; live due ingress hot reload, real scheduled object backup/recovery, Coolify deployment persistence, certificate rotation and operational monitoring acceptance remain separate gates. Use the targeted autonomous operations verifier for the new implementation. Re-run observation-only checks after the normal ten-minute token and fifteen-minute database polling intervals to compare the live timestamps. Do not run global Docker pruning.

## Local consumers

See [public connection contract](../CONTRACT.md), [consumers](DESKTOP-CONSUMERS.md), [authenticated Temporal](DESKTOP-TEMPORAL.md), [integration](DESKTOP-INTEGRATION.md), [backup](DESKTOP-BACKUP.md) and [ingress](DESKTOP-SUPPORT.md). Allocate credentials only for an artefact that needs them; never distribute bootstrap or control-plane credentials. The explicit operator maintenance command stores redacted observations in %LOCALAPPDATA%\NuxtLayers\operations\status.json. No synthetic result establishes production readiness or business correctness.

Follow [owner acceptance](DESKTOP-OWNER-ACCEPTANCE.md) for the end-to-end execution and restart evidence. No accepted runtime result is inferred from the committed code.

Optional [processing tools](DESKTOP-OPTIONAL-PROCESSING.md) and protocol monitoring are retained. For independent database repository custody, supply `-DatabaseBackupRoot <existing-protected-directory>` on first provisioning. Older recovery and Temporal profiles are refused pending explicit migration; preserve existing data, certificates, keys, repository files and scheduled-task configuration.

## Development readiness and subsequent artefact integration

Follow [development readiness](DESKTOP-DEVELOPMENT-READINESS.md) for the final isolated certificate and Docker shutdown/restart checks. Use the [machine-readable consumer manifest](../desktop/contracts/infrastructure-consumer.json) and [deferred acceptance register](../desktop/contracts/deferred-acceptance.json) when developing each artefact. Optional application-specific backup profiles, consumer identities and Coolify deployment are deferred until the relevant owner and host composition need them. Development readiness does not imply full installation acceptance.

## Email provider

Retain the existing local Mailpit service for synthetic acceptance. Zoho CPaaS live delivery is a separate disabled-by-default planned profile, subject to [email provider activation requirements](EMAIL-PROVIDERS.md); it must not change or replace the default synthetic route. No account or secret is required to start Desktop.

## Upgrade existing installation

Use [DESKTOP-UPGRADE.md](DESKTOP-UPGRADE.md), beginning with `scripts/update-infrastructure.ps1 -Stage Inventory`. Do not use retirement or initial provisioning to update a live installation. A pending application upgrade must be reconciled before ordinary startup.
