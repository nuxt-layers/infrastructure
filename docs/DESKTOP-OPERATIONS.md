# Desktop operational tools

Use start-desktop-stack.ps1 with a locally reviewed image lock and both explicit risk switches. It orchestrates existing independent projects without modifying native Debian. Existing persistent containers restart with Docker Desktop; missing or manually stopped containers require explicit reconciliation.

get-desktop-status.ps1 emits redacted container observations only. Healthy means a container health check succeeded, not business readiness. No public endpoint or shared operator credentials.

invoke-desktop-ontology.ps1 runs a bounded, network-disabled Jena process on owner-supplied Turtle schema, data and SHACL shapes. It returns a Turtle validation report and nonzero exit on failure. There is no remote SPARQL service, persistent ontology authority or arbitrary code input. Consumers must apply their own semantic and authorisation rules.

invoke-desktop-file-backup.ps1 supports explicit restic initialisation, backup, integrity checks and restore into an independent empty directory. Use an independently protected repository and password file, and a consistent owner-approved export as the source (never a live PostgreSQL data directory or live SeaweedFS data files). Same-drive copies do not protect against physical failure. No automatic deletion or retention pruning.

These are operational building blocks, not an accepted full backup policy. Live database pgBackRest integration, consistent object export, scheduling, authenticated Temporal integration, Coolify registration and scoped consumer provisioning remain outstanding.
