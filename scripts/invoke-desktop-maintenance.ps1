#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Configuration)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\operations'
$config = Get-Content -LiteralPath $Configuration -Raw | ConvertFrom-Json -AsHashtable
if ($config.fileBackups) { throw 'Legacy maintenance configuration; re-register through register-desktop-maintenance.ps1 before running.' }
$guard = [IO.File]::Open((Join-Path $dir 'maintenance.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $now = [datetime]::UtcNow
    $result = [ordered]@{ observedAt=$now.ToString('o'); containers=@(); databaseBackup='not-configured'; fileBackup='not-configured'; objectBackup='not-configured'; ingress='unknown'; temporalTokens='not-configured'; temporalCertificates=@(); outcome='unknown' }
    $path = Join-Path $dir 'status.json'
    function Publish {
        $tmp = "$path.tmp"
        $result | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $tmp -Encoding utf8
        [IO.File]::Move($tmp,$path,$true)
    }
    function Due([string]$Name,[int]$Hours) {
        $marker = Join-Path $dir "$Name.success"
        if (-not (Test-Path -LiteralPath $marker)) { return $true }
        return ((Get-Item -LiteralPath $marker).LastWriteTimeUtc -le $now.AddHours(-$Hours))
    }
    function Mark([string]$Name) { Set-Content -LiteralPath (Join-Path $dir "$Name.success") -Value ([datetime]::UtcNow.ToString('o')) }
    try {
        $result.containers = @((& (Join-Path $PSScriptRoot 'get-desktop-status.ps1')) | ConvertFrom-Json)
        if (Test-Path (Join-Path $env:LOCALAPPDATA 'NuxtLayers/development/temporal-security/enabled')) {
            try {
                $result.temporalCertificates=@((& (Join-Path $PSScriptRoot 'get-desktop-credential-health.ps1')) | ConvertFrom-Json)
                $tokenTask=Get-ScheduledTaskInfo -TaskName 'NuxtLayers-Desktop-CredentialMaintenance'
                if ($tokenTask.LastTaskResult -ne 0 -or $tokenTask.LastRunTime -lt (Get-Date).AddMinutes(-30)) { throw 'Credential maintenance stale or failed.' }
                $result.temporalTokens='maintenance-observed'
            } catch { $result.temporalTokens='failed' }
        }
        try {
            & (Join-Path $PSScriptRoot 'configure-desktop-ingress.ps1') -Operation Ensure | Out-Null
            & (Join-Path $PSScriptRoot 'verify-desktop-support.ps1') | Out-Null
            $result.ingress = 'dns-tls-route-verified'
        } catch { $result.ingress = 'degraded' }
        if ($config.databaseBackup) {
            $result.databaseBackup = 'unknown'
            if (Due 'database' 24) {
                try {
                    & (Join-Path $PSScriptRoot 'invoke-desktop-database-backup.ps1') -Operation Backup -Type full | Out-Null
                    Mark 'database'
                    $result.databaseBackup = 'backup-completed-not-restore-verified'
                } catch { $result.databaseBackup = 'failed' }
            } else { $result.databaseBackup = 'previous-backup-not-restore-verified' }
        }
        if ($config.fileBackup) {
            $result.fileBackup = 'unknown'
            if (Due 'files' 24) {
                try {
                    $f = $config.fileBackup
                    & (Join-Path $PSScriptRoot 'invoke-desktop-file-backup.ps1') -ImageLock $config.imageLock -SourceDirectory $f.sourceDirectory -RepositoryDirectory $f.repositoryDirectory -PasswordFile $f.passwordFile -Operation Backup | Out-Null
                    Mark 'files'
                    $result.fileBackup = 'backup-completed-not-restore-verified'
                } catch { $result.fileBackup = 'failed' }
            } else { $result.fileBackup = 'previous-backup-not-restore-verified' }
        }
        if ($config.objectBackup) {
            $result.objectBackup = 'scheduled-not-restore-verified'
            if ((Get-Date).Hour -eq $config.objectBackup.hour -and (Due 'objects' 23)) {
                try {
                    $o=$config.objectBackup
                    & (Join-Path $PSScriptRoot 'invoke-desktop-object-backup.ps1') -ImageLock $config.imageLock -RepositoryDirectory $o.repositoryDirectory -PasswordFile $o.passwordFile -AcceptObjectDowntime | Out-Null
                    Mark 'objects'
                    $result.objectBackup='backup-completed-not-restore-verified'
                } catch { $result.objectBackup='failed' }
            }
            if ((Due 'objects' 48) -and $result.objectBackup -ne 'failed') { $result.objectBackup='overdue' }
        }
        $result.outcome = if (@($result.containers | Where-Object state -in @('missing','unavailable','degraded','unknown')).Count -or $result.ingress -eq 'degraded' -or $result.temporalTokens -eq 'failed' -or @($result.temporalCertificates | Where-Object state -ne 'current').Count -or $result.databaseBackup -eq 'failed' -or $result.fileBackup -eq 'failed' -or $result.objectBackup -in @('failed','overdue')) { 'degraded' } else { 'observed-not-full-readiness' }
    } finally { Publish }
    if ($result.outcome -eq 'degraded') { throw 'Desktop maintenance detected degraded resources; inspect protected status.json.' }
} finally { $guard.Dispose() }
