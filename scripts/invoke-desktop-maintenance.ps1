#Requires -Version 7
# Explicit operator action only; never registered with Windows Task Scheduler.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Configuration,[switch]$RunObjectBackup)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$dir=Join-Path $env:LOCALAPPDATA 'NuxtLayers/operations'
$config=Get-Content -LiteralPath $Configuration -Raw | ConvertFrom-Json -AsHashtable
if ($RunObjectBackup -and -not $config.objectBackup) { throw 'Object backup is not configured.' }
$guard=[IO.File]::Open((Join-Path $dir 'maintenance.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $result=[ordered]@{
        observedAt=[datetime]::UtcNow.ToString('o');containers=@()
        containerObservation='unknown';databaseBackup=@{}
        fileBackup='not-inspected';objectBackup='not-inspected'
        ingress='unknown';temporalTokens='unknown';temporalCertificates=@()
        outcome='unknown';failures=@()
    }
    try {
        try {
            $result.containers=@((& (Join-Path $PSScriptRoot 'get-desktop-status.ps1')) | ConvertFrom-Json)
            $result.containerObservation='observed'
            if (@($result.containers | Where-Object state -in @('missing','unavailable','degraded','unknown')).Count) { $result.failures+='container-state' }
        } catch { $result.failures+='container-observation' }
        try {
            $result.temporalCertificates=@((& (Join-Path $PSScriptRoot 'get-desktop-credential-health.ps1')) | ConvertFrom-Json)
            $token=Get-Content -LiteralPath (Join-Path $dir 'temporal-maintenance/status.json') -Raw | ConvertFrom-Json
            if ($token.state -ne 'observed' -or [datetimeoffset]::Parse([string]$token.observedAt) -lt [datetimeoffset]::UtcNow.AddMinutes(-30)) { throw 'Token renewal unavailable.' }
            $result.temporalTokens='maintenance-observed'
            if (@($result.temporalCertificates | Where-Object state -ne 'current').Count) { $result.failures+='temporal-certificates' }
        } catch { $result.temporalTokens='failed';$result.failures+='temporal-maintenance' }
        try {
            $ingress=Get-Content -LiteralPath (Join-Path $dir 'ingress-maintenance/status.json') -Raw | ConvertFrom-Json
            if ($ingress.state -ne 'desired-written-not-protocol-verified' -or [datetimeoffset]$ingress.observedAt -lt [datetimeoffset]::UtcNow.AddMinutes(-35)) { throw 'Ingress maintenance stale or degraded.' }
            & (Join-Path $PSScriptRoot 'verify-desktop-support.ps1') | Out-Null
            $result.ingress='dns-tls-route-verified'
        } catch { $result.ingress='degraded';$result.failures+='ingress' }
        if ($config.databaseBackup) {
            foreach ($service in @('postgres-app','postgres-temporal')) {
                try {
                    $ids=@(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-development' --filter "label=com.docker.compose.service=$service")
                    if ($ids.Count -ne 1) { throw 'Database unavailable.' }
                    $observation=docker exec -u postgres $ids[0] cat /backup/.nuxt-layers-maintenance.json | ConvertFrom-Json
                    if ([datetimeoffset]::Parse([string]$observation.observedAt) -lt [datetimeoffset]::UtcNow.AddMinutes(-35)) { throw 'Stale backup evidence.' }
                    if ($observation.state -notin @('backup-running','backup-completed-not-restore-verified','previous-backup-not-restore-verified','waiting-for-database','waiting-for-initial-operator-backup','invalid-success-marker','clock-invalid','failed')) { throw 'Invalid evidence.' }
                    $result.databaseBackup[$service]=$observation.state
                    if ($observation.state -notin @('backup-completed-not-restore-verified','previous-backup-not-restore-verified')) { $result.failures+="backup-$service" }
                } catch { $result.databaseBackup[$service]='unknown';$result.failures+="backup-$service" }
            }
        } else { $result.databaseBackup.state='not-configured' }
        if ($config.fileBackup) {
            . (Join-Path $PSScriptRoot 'desktop-file-maintenance-profile.ps1')
            $result.fileBackup=Get-DesktopFileMaintenanceState $config $dir
            if ($result.fileBackup -notin @('backup-completed-not-restore-verified','previous-backup-not-restore-verified')) { $result.failures+='file-backup' }
        } else { $result.fileBackup='not-configured' }
        try {
            & (Join-Path $PSScriptRoot 'resume-desktop-object-service.ps1') | Out-Null
            $objectPath=Join-Path $env:LOCALAPPDATA 'NuxtLayers/development/object-control/status.json'
            $object=Get-Content -LiteralPath $objectPath -Raw | ConvertFrom-Json
            if ([datetimeoffset]$object.observedAt -lt [datetimeoffset]::UtcNow.AddMinutes(-5)) { throw 'Object controller observation stale.' }
            $result.objectBackup=$object.state
            if ($object.state -in @('failed','restart-recovery-required','configuration-invalid','invalid-success-marker','clock-invalid','writer-busy-or-interrupted')) { $result.failures+='object-controller' }
            if ($RunObjectBackup) {
                $o=$config.objectBackup
                & (Join-Path $PSScriptRoot 'invoke-desktop-object-backup.ps1') -ImageLock $config.imageLock -RepositoryDirectory $o.repositoryDirectory -PasswordFile $o.passwordFile -AcceptObjectDowntime | Out-Null
                $result.objectBackup='backup-completed-not-restore-verified'
            }
        } catch { $result.objectBackup='failed';$result.failures+='object-recovery' }
        try {
            $monitor=Get-Content -LiteralPath (Join-Path $dir 'monitor/status.json') -Raw | ConvertFrom-Json
            if ($monitor.outcome -ne 'observed-not-full-readiness' -or [datetimeoffset]$monitor.observedAt -lt [datetimeoffset]::UtcNow.AddMinutes(-5)) { throw 'Monitoring unavailable.' }
            $result.monitor='observed-not-full-readiness'
        } catch { $result.monitor='degraded';$result.failures+='monitor' }
        $result.outcome=if ($result.failures.Count) { 'degraded' } else { 'observed-not-full-readiness' }
    } finally {
        $path=Join-Path $dir 'status.json'
        $result | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath "$path.tmp" -Encoding utf8
        [IO.File]::Move("$path.tmp",$path,$true)
    }
    if ($result.outcome -eq 'degraded') { throw 'Desktop maintenance has degraded or unknown evidence; inspect protected status.json.' }
} finally { $guard.Dispose() }
