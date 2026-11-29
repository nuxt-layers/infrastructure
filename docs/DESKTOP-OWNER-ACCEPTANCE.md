# Owner execution and acceptance

Do not run these checks on native Debian or on production data. Keep the Docker Desktop profile and its protected credentials independent. A provisioning command or passing TCP check does not establish protocol security or logical recovery.

1. Obtain the reviewed source references and Jena SHA-512. The image-lock resolver records immutable registry digests without pulling or executing an image. Review licence, provenance, platform and compatibility evidence before use. No floating latest tag is accepted by the resolver.
2. Follow [full provisioning](DESKTOP-QUICKSTART.md). Approve the existing Windows and management boundaries, local CA migration if necessary, database restart and the scheduled SeaweedFS maintenance outage. Establish an independently held encrypted restic destination and separately protected password. Initialise each repository once.
3. Complete the local Coolify initial administrator and API-token onboarding; register the pinned management SSH host and run deploy-desktop-coolify-probe.ps1. Confirm the Coolify proxy remains disabled and the loopback resource is served by the expected daemon path.
4. Run the full-stack verifier. Trigger a first file and object backup before relying on scheduled recovery. Use the existing scoped role, Postgres phase-2, Temporal H2 and supporting/hosting acceptance suites against disposable fixtures; verify actual Desktop runtime credentials independently. Do not run destructive fixtures against persistent development volumes.
5. Perform the independent recovery drill; inspect application tables/extensions and Temporal history with their owners, verify object buckets, metadata and checksums using restored scoped credentials, and restore the file backup into an empty separate directory. Do not promote or overwrite live data.
6. Quit and restart Docker Desktop without running the provisioning script. Verify all previously provisioned containers and scoped token/file maintenance workers restart, database-local backup scheduling resumes, Coolify's daemon path and probe survive, scoped credentials remain usable, and no Nuxt Layers Desktop Windows tasks exist. Verify the ingress renewal worker, the persistent management volumes and redacted monitor; configure the object controller only with an approved independent repository/window. Run verify-desktop-autonomous-operations.ps1 and perform the real scheduled object snapshot and independent restore, live due-leaf hot reload and registered deployment restart acceptance. Independent LAN/public exposure probes must confirm the local firewall and loopback policy before use. Do not publish an endpoint for these checks.
7. Record owner acceptance, observed versions, recovery-point/restore timing, failed or unknown gates and any accepted local residual risk. No production readiness or third-party provider assurance follows.

Commands:

    .\scripts\verify-desktop-stack.ps1 -CheckFileRepository -CheckObjectRepository -RestoreDrill
    .\scripts\get-desktop-credential-health.ps1
    .\scripts\get-desktop-status.ps1

The full-stack verifier cannot establish complete acceptance until live scheduled execution, independent restoration, due certificate hot reload, Coolify deployed-resource restart persistence and consumer-level evidence are supplied. Use get-desktop-status, verify-development and verify-desktop-support for development checks. No tests or builds have been run by the assistant.

## Acceptance milestones

[Development readiness](DESKTOP-DEVELOPMENT-READINESS.md) is the earlier, independent milestone. The [deferred acceptance register](../desktop/contracts/deferred-acceptance.json) assigns later gates to artefact integration or application composition. Do not require unneeded permanent consumer identities, backup profiles or a reference deployment merely to close development readiness; the full installation requirements above remain applicable at their own milestone.
