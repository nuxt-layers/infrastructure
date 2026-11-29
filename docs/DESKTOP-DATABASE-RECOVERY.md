# Desktop database recovery integration

Use the single persistent pgBackRest lifecycle described in [Desktop backup](DESKTOP-BACKUP.md). Supply `-DatabaseBackupRoot` to the initial full-stack provisioning or `-BackupRoot` to the backup-enablement script for separate protected application and Temporal directories outside the Docker volumes. The previous database-recovery.env profile and overlay are not automatically migrated; existing data, repositories, keys and scheduled tasks require explicit operator reconciliation. Never silently fall back to a non-archiving profile.
