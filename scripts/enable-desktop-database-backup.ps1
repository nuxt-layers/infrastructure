#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^[0-9][0-9a-zA-Z.+:~-]*$')][string]$PgBackRestVersion,
      [string]$BackupRoot,[string]$RecoveryKeyDirectory,[System.Collections.IDictionary]$PreparedDatabaseImages,[switch]$AcceptDatabaseRestart)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if (-not $AcceptDatabaseRestart) { throw 'Explicit database restart approval required; preserve an independent recovery copy first.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or $env:COMPOSE_FILE -or $env:COMPOSE_PROFILES -or $env:LOCAL_CONFIG_DIR -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Unmodified Docker Desktop Linux context required.' }
& (Join-Path $PSScriptRoot 'setup-local-windows.ps1')
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
if (Test-Path -LiteralPath (Join-Path $dir 'application-upgrade-pending.json')) { throw 'Application upgrade recovery is pending. Do not recreate or retag the database; review DESKTOP-UPGRADE.md.' }
if (-not (Test-Path (Join-Path $dir 'development.env'))) { throw 'Provision development first.' }
. (Join-Path $PSScriptRoot 'desktop-backup-repositories.ps1')
Assert-NoLegacyDesktopProfile $dir
$backup = Join-Path $dir 'backrest'
$guard = [IO.File]::Open((Join-Path $dir 'backrest.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $base = @('compose','--project-name','nuxt-layers-development','--env-file',(Join-Path $dir 'development.env'),'-f',(Join-Path $root 'hosting/compose.local.yaml'))
    $volumes = @(docker volume ls --filter 'label=com.docker.compose.project=nuxt-layers-development' --format '{{.Name}}')
    foreach ($name in @('app_data','temporal_data')) {
        if ("nuxt-layers-development_$name" -notin $volumes) { throw 'Existing database volumes required.' }
    }
    if ($RecoveryKeyDirectory) {
        if (-not $BackupRoot) { throw 'Recovery key custody requires independent repository configuration.' }
        . (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
        $keys=Resolve-IndependentInfrastructureDirectory $RecoveryKeyDirectory (Get-DesktopInfrastructureRoot)
        $repo=Resolve-IndependentInfrastructureDirectory $BackupRoot (Get-DesktopInfrastructureRoot)
        if ((Test-InfrastructurePathWithin $keys $repo) -or (Test-InfrastructurePathWithin $repo $keys)) { throw 'Separate key and repository custody required.' }
    }
    if (-not (Test-Path $backup)) {
        if ($RecoveryKeyDirectory -and @(Get-ChildItem -LiteralPath $keys -Force).Count) { throw 'New recovery key directory must be empty.' }
        if ('nuxt-layers-development_app_backup' -in $volumes -or 'nuxt-layers-development_temporal_backup' -in $volumes) { throw 'Backup volumes exist without credentials. Recover first.' }
        $null = New-Item -ItemType Directory -Path $backup
        if ($BackupRoot) {
            $destination = (Resolve-Path -LiteralPath $BackupRoot).Path
            if (-not (Test-Path -LiteralPath $destination -PathType Container) -or ((Get-Item -LiteralPath $destination).Attributes -band [IO.FileAttributes]::ReparsePoint) -or $destination -match '[\r\n\x27]') { throw 'Invalid independent backup root.' }
            if ([IO.Path]::GetPathRoot($destination) -eq [IO.Path]::GetPathRoot($dir)) { Write-Warning 'Verify independent physical custody; same-drive repositories are not disaster recovery.' }
            $app = Join-Path $destination 'application'
            $temporal = Join-Path $destination 'temporal'
            foreach ($repository in @($app,$temporal)) { if (Test-Path -LiteralPath $repository) { throw 'Existing repository; reconcile explicitly.' } }
            $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
            foreach ($repository in @($app,$temporal)) {
                New-Item -ItemType Directory -Path $repository | Out-Null
                icacls $repository /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
            }
            @("DESKTOP_APP_BACKUP_DIR='$($app.Replace('\','/'))'","DESKTOP_TEMPORAL_BACKUP_DIR='$($temporal.Replace('\','/'))'") | Set-Content -LiteralPath (Join-Path $backup 'repositories.env') -Encoding utf8
        }
        foreach ($name in @('app-password','temporal-password')) {
            [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant() | Set-Content -LiteralPath (Join-Path $backup $name) -Encoding utf8 -NoNewline
        }
        Set-Content -LiteralPath (Join-Path $backup 'package-version') -Value $PgBackRestVersion -NoNewline
        if ($PreparedDatabaseImages -and $RecoveryKeyDirectory -and $BackupRoot) {
            # Only fresh explicitly prepared installations receive automatic expiry.
            Copy-Item -LiteralPath (Join-Path $root 'desktop/backup-retention.json') -Destination (Join-Path $backup 'retention.json')
        }
    }
    foreach ($name in @('app-password','temporal-password','package-version')) {
        if (-not (Test-Path -LiteralPath (Join-Path $backup $name) -PathType Leaf)) { throw 'Partial backup configuration; reconcile explicitly.' }
    }
    if ($RecoveryKeyDirectory) {
        $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        icacls $keys /inheritance:r /grant:r "*$($sid):(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
        foreach ($name in @('app-password','temporal-password')) {
            $source=Join-Path $backup $name
            $target=Join-Path $keys $name
            if (-not (Test-Path -LiteralPath $target)) { [IO.File]::Copy($source,$target,$false) }
            if (-not (Test-Path -LiteralPath $target -PathType Leaf) -or ((Get-Item -LiteralPath $target -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) -or
                (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash) { throw 'Recovery key custody differs; never overwrite.' }
        }
        Set-Content -LiteralPath (Join-Path $backup 'recovery-key-directory') -Value $keys -NoNewline
    }
    if ((Get-Content -LiteralPath (Join-Path $backup 'package-version') -Raw) -ne $PgBackRestVersion) { throw 'Explicit package upgrade required.' }
    $repositories = Get-DesktopBackupRepositories $dir
    if ($BackupRoot) {
        $requested = (Resolve-Path -LiteralPath $BackupRoot).Path
        if (-not $repositories -or [IO.Path]::GetFullPath($repositories.app) -ne [IO.Path]::GetFullPath((Join-Path $requested 'application')) -or [IO.Path]::GetFullPath($repositories.temporal) -ne [IO.Path]::GetFullPath((Join-Path $requested 'temporal'))) { throw 'Existing backup profile differs; explicit repository migration required.' }
    }
    $overlay = $base + @(Get-DesktopBackupOverlay $dir $root)
    $images = @{
        'nuxt-layers/desktop-app-backrest:local'='nuxt-layers/postgres-extended:pg18-dev'
        'nuxt-layers/desktop-temporal-backrest:local'='postgres:18-bookworm@sha256:e742a2668255221388004f3a42b6150a2103f5054ab3a4a93ae9e4f01e551c35'
    }
    foreach ($tag in $images.Keys) {
        if ($PreparedDatabaseImages) {
            $key=if($tag -eq 'nuxt-layers/desktop-app-backrest:local'){'applicationBackup'}else{'temporalBackup'}
            if ($PreparedDatabaseImages[$key] -notmatch '^sha256:[a-f0-9]{64}$' -or (docker image inspect --format '{{.Id}}' $tag).Trim() -ne $PreparedDatabaseImages[$key]) { throw 'Prepared backup derivative identity differs.' }
            continue
        }
        if (-not (Test-Path (Join-Path $backup 'initial-backup-completed')) -or -not @(docker image ls --filter "reference=$tag" --format '{{.ID}}').Count) {
            docker build --build-arg "POSTGRES_BASE=$($images[$tag])" --build-arg "PGBACKREST_VERSION=$PgBackRestVersion" -t $tag (Join-Path $root 'desktop/backup')
        }
    }
    if (Test-Path (Join-Path $dir 'temporal-security/enabled')) {
        $overlay += @('-f',(Join-Path $root 'desktop/compose.temporal-security.yaml'))
    }
    . (Join-Path $PSScriptRoot 'desktop-temporal-profile.ps1')
    $overlay+=@(Get-DesktopCurrentTemporalOverlay $dir $root)
    # The intent marker prevents ordinary startup reverting either database to a non-archiving image.
    Set-Content -LiteralPath (Join-Path $backup 'enabled') -Value 'desktop-v1' -NoNewline
    docker @overlay up -d --wait --wait-timeout 180 postgres-app postgres-temporal
    foreach ($service in @('postgres-app','postgres-temporal')) {
        docker @overlay exec -T -u postgres $service backrest stanza-create
        docker @overlay exec -T -u postgres $service backrest check
        docker @overlay exec -T -u postgres $service backrest --type=full backup
    }
    Set-Content -LiteralPath (Join-Path $backup 'initial-backup-completed') -Value ([datetime]::UtcNow.ToString('o'))
    Write-Host 'Independent encrypted database repositories initialised. Restore acceptance and independent backup custody remain required.'
} finally { $guard.Dispose() }
