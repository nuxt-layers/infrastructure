# Dot-source helper for persistent Desktop backup configuration.
function Get-DesktopBackupRepositories([string]$ConfigDirectory) {
    $path = Join-Path $ConfigDirectory 'backrest/repositories.env'
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    $lines = @(Get-Content -LiteralPath $path)
    if ($lines.Count -ne 2) { throw 'Invalid backup repository configuration.' }
    $result = @{}
    foreach ($line in $lines) {
        if ($line -notmatch "^DESKTOP_(APP|TEMPORAL)_BACKUP_DIR='([^']+)'$") { throw 'Invalid backup repository path.' }
        $kind = $Matches[1].ToLowerInvariant()
        $directory = $Matches[2]
        if ($result.ContainsKey($kind) -or -not (Test-Path -LiteralPath $directory -PathType Container) -or ((Get-Item -LiteralPath $directory).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Backup repository unavailable or unsafe.' }
        $result[$kind] = $directory
    }
    if (-not $result.app -or -not $result.temporal -or $result.app -eq $result.temporal) { throw 'Separate backup repositories required.' }
    return $result
}
function Get-DesktopBackupOverlay([string]$ConfigDirectory,[string]$Root) {
    $argsList = @('-f',(Join-Path $Root 'desktop/compose.backup.yaml'))
    $repositories = Get-DesktopBackupRepositories $ConfigDirectory
    if ($repositories) {
        foreach ($name in @('DESKTOP_APP_BACKUP_DIR','DESKTOP_TEMPORAL_BACKUP_DIR')) {
            if (Test-Path "Env:$name") { throw "Unset $name before using the persisted backup profile." }
        }
        $argsList += @('--env-file',(Join-Path $ConfigDirectory 'backrest/repositories.env'),'-f',(Join-Path $Root 'desktop/compose.backup.external.yaml'))
    }
    . (Join-Path $PSScriptRoot 'desktop-backup-retention.ps1')
    if (Get-DesktopBackupRetention $ConfigDirectory) {
        if (-not $repositories) { throw 'Retention requires an independent repository profile.' }
        $argsList += @('-f',(Join-Path $Root 'desktop/compose.backup.retention.yaml'))
    }
    return $argsList
}
function Assert-NoLegacyDesktopProfile([string]$ConfigDirectory) {
    foreach ($name in @('database-recovery.env','state/database-recovery-enabled','temporal-security.env','state/temporal-security-enabled')) {
        if (Test-Path -LiteralPath (Join-Path $ConfigDirectory $name)) { throw 'Legacy Desktop security or recovery profile detected; preserve existing data, repositories and keys, and reconcile explicitly before startup.' }
    }
}
