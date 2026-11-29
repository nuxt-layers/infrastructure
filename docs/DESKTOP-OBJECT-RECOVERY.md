# Consistent local object recovery

SeaweedFS runs as a single persistent Desktop service. Infrastructure owns the physical recovery copy, not Storage's object-level semantics. The backup script shares the S3 provisioning lock, stops the provider gracefully, refuses an unclean shutdown or another running volume consumer, and backs up the stopped data volume read-only plus the matching S3 configuration and exact image manifest to an encrypted restic repository. It records a protected restart intent before stopping and attempts to restart the original container in a finally block. Separate credential maintenance can reconcile an interrupted restart when the backup lock is free, only for the exact original service and volume. This is a cold provider snapshot, not a portable S3 logical export or a cross-database atomic backup. Applications must tolerate the approved maintenance outage and reconcile writes in flight.

Use a separately protected repository and password outside the infrastructure configuration tree. The object repository can be dedicated or share a restic repository with tagged file snapshots. Never choose a live volume as an ordinary file backup source.

    .\scripts\invoke-desktop-object-backup.ps1 -ImageLock <lock> -RepositoryDirectory <repo> -PasswordFile <password> -Operation Initialise
    .\scripts\invoke-desktop-object-backup.ps1 -ImageLock <lock> -RepositoryDirectory <repo> -PasswordFile <password> -AcceptObjectDowntime
    .\scripts\invoke-desktop-object-backup.ps1 -ImageLock <lock> -RepositoryDirectory <repo> -PasswordFile <password> -Operation Restore -RestoreId object-drill

The Restore operation verifies the files against the restic snapshot and starts a separate provider in an internal network, without published ports or a live volume. Preserve the recovery copy until Storage-owner bucket, metadata, representative object checksums and access-denial evidence are complete. It does not promote or overwrite the live service. Same-machine backup custody is not disaster recovery.

To schedule daily snapshots, supply the object repository/password and explicit AcceptObjectDowntime to start-desktop-stack or register-desktop-maintenance. The scheduled task runs after the configured local hour, once per rolling day when Docker is available; do not enable during active consumer workloads unless the outage is acceptable. No automatic pruning.
