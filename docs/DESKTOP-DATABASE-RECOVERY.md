# Desktop database recovery integration

The Desktop-only overlay preserves existing named data volumes and adds separate encrypted pgBackRest repositories for application and Temporal PostgreSQL. Never archive into application object storage or mount live database directories into restic.

Before activation, stop consumers, obtain a verified independent recovery baseline, choose a protected backup root, review exact pgBackRest package compatibility and ensure sufficient disk space. From elevated PowerShell:

    .\scripts\prepare-desktop-database-recovery.ps1 -BackupRoot <existing-protected-directory> -PgBackRestVersion <reviewed-version> -ConfirmMaintenanceBaseline

Escrow the repository passwords separately from the workstation and verify postgres can write both backup directories. The protected development directory contains database-recovery.env; never print or commit it. Activate during maintenance:

    .\scripts\start-development.ps1 -AcceptLocalResidualRisk -ActivateDatabaseRecovery

Or supply -ActivateDatabaseRecovery to start-desktop-stack.ps1. This builds the recovery images locally, preserves the selected profile marker before changing containers, creates stanzas and checks WAL archiving before releasing startup. On subsequent provisioning the recovery profile is automatically selected; missing configuration or destinations cause refusal rather than silent archive removal. Restarted existing containers retain the overlay settings. A partial activation requires operator reconciliation. Do not remove the marker or regenerate keys.

Run invoke-desktop-database-backup.ps1 -Operation Full, then Check and Info. Verify independent restore through recovery acceptance before registering register-desktop-backup-task.ps1 -ConfirmRecoveryAccepted. Daily interactive-user task defaults to 02:00; Docker Desktop must be available. Restore acceptance, filesystem permissions, package compatibility and physical independence require owner evidence. No tests/builds performed by the assistant or production RPO/RTO asserted.
