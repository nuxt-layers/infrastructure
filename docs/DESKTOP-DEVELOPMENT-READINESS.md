# Infrastructure development-readiness milestone

## Distinct acceptance stages

1. **Infrastructure development ready:** reproducible provider stack, scoped provisioning and machine-readable contracts, Docker-owned lifecycle, isolated maintenance/recovery and certificate checks. No permanent application consumers or backup policy invented for acceptance.
2. **Artefact integration:** each consuming artefact exercises real scoped connection, authorisation, schema/data semantics, failure and recovery requirements with its own fixtures and applicable provider.
3. **Installation acceptance:** host composition orchestrates initialisation, complete deployment, installation recovery, independent backup custody and operational assurance. A development PASS does not waive later gates.

The canonical public discovery manifest is [infrastructure-consumer.json](../desktop/contracts/infrastructure-consumer.json), versioned by its [schema](../desktop/contracts/infrastructure-consumer.schema.json). The [deferred acceptance register](../desktop/contracts/deferred-acceptance.json) records gate identifiers, owners, procedures and milestones. These are repository-relative paths, not URLs for an application runtime to fetch. Pin the infrastructure repository revision when using the manifest in development tooling. The architecture repository remains governing; this manifest describes the implemented Desktop profile, not new provider-neutral domain interfaces.

Use the current resource's connection schema, allocation procedure and exact role. The state root is %LOCALAPPDATA%\NuxtLayers on the operator workstation; connection directories are templates, not actual credentials. Only the authorised host supplies the appropriate material. Container addresses are available only on explicitly assigned networks; the emitted Windows connection files retain their documented loopback schema. Host composition translates connections to its runtime context. Never share the bootstrap identity, private Temporal database network, Coolify control network or Docker socket with consumers. The legacy storage-owner schema/script are superseded by object-owner.

## Final development acceptance

With the current Docker Desktop installation running, execute from the infrastructure repository:

    .\scripts\verify-desktop-consumer-contract.ps1
    .\scripts\verify-desktop-development-readiness.ps1 -Operation Certificates
    .\scripts\verify-desktop-development-readiness.ps1 -Operation Capture

The first command validates the manifest against its schema and resolves all referenced files and gate IDs without opening runtime secrets. The second runs actual Temporal leaf/authority rotation *staging* against disposable certificates, signer/JWKS and consumer manifests. It verifies trust, key usage, changed leaves, scope and signatures, source immutability and invalid manifest refusal. It does not stop or rotate the live Temporal service. It also starts a disposable Traefik and nginx site on a dedicated internal Docker network, presents an expiring synthetic leaf, runs the real renewal implementation, and probes the exact newly served SHA-256 certificate fingerprint and HTTP health response under the same trust root without restarting the proxy. No host ports are published. It proves before/after hot reload, not uninterrupted traffic under load. Only disposable fixture resources are removed.

Capture records scoped container identities, restart policies, management volume creation timestamps, public SSH host fingerprint and probe content. Then quit Docker Desktop using its tray Quit action; do not merely close the GUI:

    .\scripts\verify-desktop-development-readiness.ps1 -Operation VerifyStopped

This checks the engine is unavailable, application/backend processes are absent, the Docker WSL distribution is stopped and legacy scheduled tasks are absent. It does not terminate processes, stop other WSL distributions or claim all cached memory is reclaimed.

Start Docker Desktop normally. Do not rerun provisioning. Once the containers are running:

    .\scripts\verify-desktop-development-readiness.ps1 -Operation VerifyRestarted

The verifier compares the same container IDs and new start timestamps, persistent volume identity and content, SSH identity and fresh post-restart worker observations, including both database schedulers. It runs the existing observation-only maintenance/autonomous operations checks; the earlier accepted isolated database/token/restic/object/monitor fixtures are not repeated. If starting services are not ready yet, rerun VerifyRestarted without recapturing or changing the infrastructure.

Protected local evidence is recorded under operations/development-readiness-lifecycle.json and operations/development-readiness-certificates.json. These are operator evidence, not committed credentials or claims. Review against the register and retain the actual execution output. Missing/stale evidence remains unverified; no full operational acceptance is inferred.

## Deferred until the relevant consumer exists

Keep optional file/object backup profiles unconfigured until approved independent custody, data/export consistency and outage requirements are established. Default local database backup repositories are not independent disaster recovery. Configure real Temporal and database consumer identities only during the relevant owner development. Coolify onboarding, SSH registration and deployment probe belong to host composition/application test-template deployment. Live Temporal rotation/reconnection, live due ingress reload and real SeaweedFS snapshot/restore are explicitly separate from isolated acceptance.

The full-stack verifier remains intentionally stricter and cannot certify installation acceptance solely from this milestone. The register is not a waiver, automatic gate closure or substitute for the owner-level security and recovery evidence. Do not use development credentials, synthetic mail or local trust in production. Native Debian/Coolify and future production VPS deployment remain independent.
