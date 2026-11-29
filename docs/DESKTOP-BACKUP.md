# Docker Desktop database protection and maintenance

After existing development provisioning, preserve an independent recovery copy of both databases and their protected configuration before approving the first restart. Supply the exact reviewed pgBackRest Debian package version (same review as the recovery acceptance fixture).

    .\scripts\enable-desktop-database-backup.ps1 -PgBackRestVersion <reviewed-version> -AcceptDatabaseRestart
    .\scripts\invoke-desktop-database-backup.ps1 -Operation Check
    .\scripts\invoke-desktop-database-backup.ps1 -Operation Info

The overlay retains the existing database volumes, extension image lineage and private network, and adds separate encrypted WAL/backup volumes. Archive failure is not suppressed. The enabled marker prevents ordinary Desktop startup from reverting to images without archiving. Keep the protected backrest password files separately recoverable. No automatic expiry: monitor repository and WAL growth; do not prune without retention approval. Docker volumes on the same machine are not independent disaster recovery.

Register the non-elevated logged-on operator task after enabling database protection:

    .\scripts\register-desktop-maintenance.ps1 -ImageLock <reviewed-lock> -EnableDatabaseBackup

Optionally supply all three file-backup paths for an already initialised restic repository containing owner-approved consistent exports. Never point restic at live database or object-volume files. The task records observations every 15 minutes and attempts each configured backup daily. It does not start Docker or automatically restore, delete or promote data. Inspect %LOCALAPPDATA%\NuxtLayers\operations\status.json and Scheduled Task history; stale observations are unknown. Unregister with -Remove (the ImageLock parameter is still required).

Owner acceptance: verify app and Temporal separately using the existing disposable recovery suites; inspect live repository info, WAL archiving and backup growth; verify restart preserves the archiving images; restore each repository into an independent empty volume before trusting recoverability. Use restore-desktop-database.ps1 for the live repository restoration drill into an independent isolated volume. Do not restore over either live data volume. No owner tests or builds have been executed by the assistant.
