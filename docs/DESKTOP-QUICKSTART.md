# Full Docker Desktop development stack

This is the everyday Windows backend, independently of native Debian/Coolify and future Hetzner. It uses the Docker Desktop Linux engine only. Do not start the native Debian stack concurrently, modify its installation, share credentials/volumes or activate public infrastructure.

## One-time provisioning

Start Docker Desktop and use elevated PowerShell 7. Copy desktop/images.example.json to a protected local location, record reviewed immutable digest references and the Apache Jena distribution SHA-512, and obtain the matching archive. Image selections and exact pgBackRest package compatibility are owner acceptance inputs, not guessed values. Preserve a separately recoverable copy of existing data and configuration before approving database recreation.

    docker context use desktop-linux
    .\scripts\start-desktop-stack.ps1 -ImageLock <reviewed-lock> -PgBackRestVersion <reviewed-package-version> -JenaArchive <verified-archive> -AcceptLocalResidualRisk -AcceptManagementAuthority -AcceptDatabaseRestart

If migrating from the former self-signed fixture, add -AcceptIngressTrustChange. The new local CA is explicitly trusted by consumers, never installed in the Windows system trust store.

Coolify administrator onboarding and token creation are explicit security decisions. Once local onboarding is done, register the management host using the verified SSH fingerprint printed during startup:

    .\scripts\register-desktop-coolify-host.ps1 -ApiToken (Read-Host -AsSecureString) -ExpectedHostFingerprint SHA256:<fingerprint> -AcceptManagementAuthority

The registration script requests validation without installation or automatic proxy start. Confirm actual validation and keep the Coolify proxy disabled; Traefik is the independent local ingress. Coolify's production-mode host bind path compatibility and real deployment are not accepted by registration alone.

Prepare an independently held restic repository and an owner-approved consistent export. Use invoke-desktop-file-backup.ps1 -Operation Initialise once, then rerun start-desktop-stack.ps1 with -FileSourceDirectory, -FileRepositoryDirectory and -FilePasswordFile to schedule file backups. For consistent object-provider protection, configure -ObjectRepositoryDirectory, -ObjectPasswordFile and -AcceptObjectDowntime; see [object recovery](DESKTOP-OBJECT-RECOVERY.md). The cold snapshot stops SeaweedFS in the approved window. No live-volume dump or automatic promotion.

## Everyday use

Start Docker Desktop. The provisioned containers are persistent and restart unless stopped. Ontology is an on-demand prepared local runtime, not an always-running network service. The logged-on operator maintenance task refreshes Temporal tokens, observes services, renews local ingress leaves and runs configured daily backups. Existing services start without another provisioning command. A manually stopped/missing service requires explicit reconciliation; do not delete volumes. Certificate authority rotation, database image upgrades and changed configuration require controlled operation.

    .\scripts\verify-desktop-stack.ps1

Optional independent database restoration drill: add -RestoreDrill. Optional full restic integrity check: add -CheckFileRepository. These are owner-executed, not previously run by the assistant.

## Local consumers

See [public connection contract](../CONTRACT.md), [consumers](DESKTOP-CONSUMERS.md), [authenticated Temporal](DESKTOP-TEMPORAL.md), [integration](DESKTOP-INTEGRATION.md), [backup](DESKTOP-BACKUP.md) and [ingress](DESKTOP-SUPPORT.md). Allocate credentials only for an artefact that needs them; never distribute bootstrap or control-plane credentials. The maintenance task stores redacted observations in %LOCALAPPDATA%\NuxtLayers\operations\status.json. No synthetic result establishes production readiness or business correctness.
