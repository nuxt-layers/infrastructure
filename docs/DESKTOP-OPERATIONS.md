# Desktop operational tools

Use [full provisioning](DESKTOP-QUICKSTART.md) with reviewed image lock and explicit risk acknowledgements. Existing persistent services restart with Docker Desktop. No background privileged provisioning, automatic public proxy or automatic data promotion.

The non-elevated logged-on operator maintenance task observes container state, verifies the local ingress DNS/TLS fixture, renews ingress leaves, refreshes scoped Temporal JWTs and attempts configured database/file backups. The protected status.json is a qualified observation; stale/missing status is unknown, not healthy.

See [database and file backup](DESKTOP-BACKUP.md), [authenticated Temporal](DESKTOP-TEMPORAL.md), [Coolify registration, Jena and S3 scope](DESKTOP-INTEGRATION.md) and the [public contract](../CONTRACT.md). The local deployment probe, cold object-provider backup/restore and controlled Temporal credential rotation are implemented. Independent backup custody, source-owner logical recovery, deployment and daemon-path persistence, certificate rotation and cross-owner protocol evidence require owner execution. Separate credential maintenance prevents long backups starving JWT renewal. No production readiness claimed.
