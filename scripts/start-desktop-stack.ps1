#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,
      [string]$PgBackRestVersion,[string]$JenaArchive,[string]$DatabaseBackupRoot,
      [string]$RecoveryKeyDirectory,[System.Collections.IDictionary]$PreparedDatabaseImages,
      [securestring]$CoolifyApiToken,[string]$ExpectedManagementFingerprint,
      [string]$FileSourceDirectory,[string]$FileRepositoryDirectory,[string]$FilePasswordFile,
      [switch]$AcceptLocalResidualRisk,[switch]$AcceptManagementAuthority,
      [switch]$AcceptDatabaseRestart,[switch]$AcceptIngressTrustChange,[switch]$AcceptManagementStorageMigration,
      [string]$ObjectRepositoryDirectory,[string]$ObjectPasswordFile,
      [switch]$AcceptObjectDowntime,[ValidateRange(0,23)][int]$ObjectBackupHour=3)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if (@(Get-ScheduledTask -TaskName 'NuxtLayers-Desktop-*' -ErrorAction SilentlyContinue).Count) { throw 'Retire legacy Windows maintenance tasks before provisioning.' }
if (-not $AcceptLocalResidualRisk -or -not $AcceptManagementAuthority) { throw 'Both explicit local risk acknowledgements are required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or $env:COMPOSE_FILE -or $env:COMPOSE_PROJECT_NAME -or $env:COMPOSE_PROFILES -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Unmodified Docker Desktop Linux engine required.' }
$lockPath = (Resolve-Path -LiteralPath $ImageLock).Path
$lock = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json -AsHashtable
foreach ($name in @('COOLIFY_IMAGE','COOLIFY_POSTGRES_IMAGE','COOLIFY_REDIS_IMAGE','DOCKER_CLI_IMAGE','TRAEFIK_IMAGE','COREDNS_IMAGE','JAVA_IMAGE','RESTIC_IMAGE','TEMPORAL_ADMIN_IMAGE','AWS_CLI_IMAGE')) {
    if ($lock[$name] -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') { throw "Reviewed image required: $name" }
}
if ($lock.JENA_SHA512 -notmatch '^[a-fA-F0-9]{128}$') { throw 'Reviewed Jena archive hash required.' }
$base = Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$backup = Join-Path $base 'development/backrest'
$ontology = Join-Path $base 'ontology/runtime.json'
. (Join-Path $PSScriptRoot 'desktop-backup-repositories.ps1')
if ($DatabaseBackupRoot -and (Test-Path (Join-Path $backup 'initial-backup-completed'))) {
    $repositories = Get-DesktopBackupRepositories (Join-Path $base 'development')
    $requested = (Resolve-Path -LiteralPath $DatabaseBackupRoot).Path
    if (-not $repositories -or [IO.Path]::GetFullPath($repositories.app) -ne [IO.Path]::GetFullPath((Join-Path $requested 'application')) -or [IO.Path]::GetFullPath($repositories.temporal) -ne [IO.Path]::GetFullPath((Join-Path $requested 'temporal'))) { throw 'Existing backup profile differs; explicit repository migration required.' }
}
if (-not (Test-Path (Join-Path $backup 'initial-backup-completed'))) {
    if (-not $PgBackRestVersion -or -not $AcceptDatabaseRestart) { throw 'Initial database backup integration requires a reviewed PgBackRestVersion and AcceptDatabaseRestart.' }
}
if (-not (Test-Path $ontology) -and -not $JenaArchive) { throw 'Initial ontology preparation requires the reviewed JenaArchive.' }
if ([bool]$CoolifyApiToken -ne [bool]$ExpectedManagementFingerprint) { throw 'Supply both the Coolify API token and verified management host fingerprint, or neither.' }
if (($FileSourceDirectory -or $FileRepositoryDirectory -or $FilePasswordFile) -and -not ($FileSourceDirectory -and $FileRepositoryDirectory -and $FilePasswordFile)) { throw 'Supply all three consistent-export restic paths or none.' }
# Resume an interrupted backup integration before ordinary startup can recreate
# databases with an outdated archive wrapper. Preserve existing volumes and secrets.
if ((Test-Path (Join-Path $backup 'enabled')) -and -not (Test-Path (Join-Path $backup 'initial-backup-completed'))) {
    & (Join-Path $PSScriptRoot 'enable-desktop-database-backup.ps1') -PgBackRestVersion $PgBackRestVersion -BackupRoot $DatabaseBackupRoot -RecoveryKeyDirectory $RecoveryKeyDirectory -PreparedDatabaseImages $PreparedDatabaseImages -AcceptDatabaseRestart
}
& (Join-Path $PSScriptRoot 'start-development.ps1') -AcceptLocalResidualRisk -ImageLock $lockPath -PreparedDatabaseImages $PreparedDatabaseImages
if (-not (Test-Path (Join-Path $backup 'initial-backup-completed'))) {
    & (Join-Path $PSScriptRoot 'enable-desktop-database-backup.ps1') -PgBackRestVersion $PgBackRestVersion -BackupRoot $DatabaseBackupRoot -RecoveryKeyDirectory $RecoveryKeyDirectory -PreparedDatabaseImages $PreparedDatabaseImages -AcceptDatabaseRestart
}
& (Join-Path $PSScriptRoot 'start-desktop-management.ps1') -ImageLock $lockPath -AcceptManagementAuthority -AcceptManagementStorageMigration:$AcceptManagementStorageMigration -PreparedImages $PreparedDatabaseImages
& (Join-Path $PSScriptRoot 'start-desktop-support.ps1') -ImageLock $lockPath -AcceptIngressTrustChange:$AcceptIngressTrustChange
if ($JenaArchive) {
    $ontologyArguments=@{ImageLock=$lockPath;JenaArchive=$JenaArchive}
    if ($PreparedDatabaseImages) {
        if ($PreparedDatabaseImages.ontology -notmatch '^sha256:[a-f0-9]{64}
}
$runtime = Get-Content -LiteralPath $ontology -Raw | ConvertFrom-Json
if ($runtime.javaImage -ne $lock.JAVA_IMAGE -or $runtime.jenaSha512 -ne $lock.JENA_SHA512 -or $runtime.imageId -notmatch '^sha256:[a-f0-9]{64}$') { throw 'Ontology runtime differs from reviewed lock.' }
docker image inspect $runtime.imageId --format '{{.Id}}' | Out-Null
if ($CoolifyApiToken) {
    & (Join-Path $PSScriptRoot 'register-desktop-coolify-host.ps1') -ApiToken $CoolifyApiToken -ExpectedHostFingerprint $ExpectedManagementFingerprint -AcceptManagementAuthority
    & (Join-Path $PSScriptRoot 'deploy-desktop-coolify-probe.ps1') -ApiToken $CoolifyApiToken -AcceptManagementAuthority
}
$maintenance = @{ImageLock=$lockPath;EnableDatabaseBackup=$true}
if ($FileSourceDirectory) {
    $maintenance.FileSourceDirectory=$FileSourceDirectory
    $maintenance.FileRepositoryDirectory=$FileRepositoryDirectory
    $maintenance.FilePasswordFile=$FilePasswordFile
} elseif (Test-Path (Join-Path $base 'operations/maintenance.json')) {
    $previous = Get-Content -LiteralPath (Join-Path $base 'operations/maintenance.json') -Raw | ConvertFrom-Json
    if ($previous.fileBackup) {
        $maintenance.FileSourceDirectory=$previous.fileBackup.sourceDirectory
        $maintenance.FileRepositoryDirectory=$previous.fileBackup.repositoryDirectory
        $maintenance.FilePasswordFile=$previous.fileBackup.passwordFile
    }
}
if ($ObjectRepositoryDirectory -or $ObjectPasswordFile -or $AcceptObjectDowntime) {
    if (-not ($ObjectRepositoryDirectory -and $ObjectPasswordFile -and $AcceptObjectDowntime)) { throw 'Object repository, password and downtime acknowledgement required.' }
    $maintenance.ObjectRepositoryDirectory=$ObjectRepositoryDirectory
    $maintenance.ObjectPasswordFile=$ObjectPasswordFile
    $maintenance.AcceptObjectDowntime=$true
    $maintenance.ObjectBackupHour=$ObjectBackupHour
} elseif (Test-Path (Join-Path $base 'operations/maintenance.json')) {
    $previous=Get-Content -LiteralPath (Join-Path $base 'operations/maintenance.json') -Raw | ConvertFrom-Json
    if ($previous.objectBackup) {
        $maintenance.ObjectRepositoryDirectory=$previous.objectBackup.repositoryDirectory
        $maintenance.ObjectPasswordFile=$previous.objectBackup.passwordFile
        $maintenance.AcceptObjectDowntime=$true
        $maintenance.ObjectBackupHour=$previous.objectBackup.hour
    }
}
& (Join-Path $PSScriptRoot 'register-desktop-maintenance.ps1') @maintenance
& (Join-Path $PSScriptRoot 'start-desktop-token-maintenance.ps1')
& (Join-Path $PSScriptRoot 'start-desktop-ingress-maintenance.ps1')
& (Join-Path $PSScriptRoot 'prepare-desktop-object-maintenance.ps1')
& (Join-Path $PSScriptRoot 'start-desktop-file-maintenance.ps1')
& (Join-Path $PSScriptRoot 'verify-development.ps1')
& (Join-Path $PSScriptRoot 'verify-desktop-support.ps1')
& (Join-Path $PSScriptRoot 'get-desktop-status.ps1')
Write-Host 'Persistent Desktop services and Docker-owned credential, ingress, database and configured backup maintenance provisioned. No Windows tasks registered.'
$registrationPath=Join-Path $base 'management/registration.json'
if (-not (Test-Path $registrationPath) -or -not (Get-Content -LiteralPath $registrationPath -Raw | ConvertFrom-Json).probeVerifiedAt) { Write-Warning 'Complete Coolify onboarding, management registration and deployment probe.' }
if (-not $maintenance.FileSourceDirectory) { Write-Warning 'File backup scheduling is not configured: supply a protected independent repository and consistent export.' }
if (-not $maintenance.ObjectRepositoryDirectory) { Write-Warning 'Automatic object snapshots not configured: approve independent repository, password and maintenance window.' }
Write-Host 'Owner protocol, deployment, cross-scope and independent recovery acceptance remain required.'
) { throw 'Prepared ontology image required.' }
        $ontologyArguments.PreparedImageId=$PreparedDatabaseImages.ontology
    }
    & (Join-Path $PSScriptRoot 'prepare-desktop-ontology.ps1') @ontologyArguments
}
$runtime = Get-Content -LiteralPath $ontology -Raw | ConvertFrom-Json
if ($runtime.javaImage -ne $lock.JAVA_IMAGE -or $runtime.jenaSha512 -ne $lock.JENA_SHA512 -or $runtime.imageId -notmatch '^sha256:[a-f0-9]{64}$') { throw 'Ontology runtime differs from reviewed lock.' }
docker image inspect $runtime.imageId --format '{{.Id}}' | Out-Null
if ($CoolifyApiToken) {
    & (Join-Path $PSScriptRoot 'register-desktop-coolify-host.ps1') -ApiToken $CoolifyApiToken -ExpectedHostFingerprint $ExpectedManagementFingerprint -AcceptManagementAuthority
    & (Join-Path $PSScriptRoot 'deploy-desktop-coolify-probe.ps1') -ApiToken $CoolifyApiToken -AcceptManagementAuthority
}
$maintenance = @{ImageLock=$lockPath;EnableDatabaseBackup=$true}
if ($FileSourceDirectory) {
    $maintenance.FileSourceDirectory=$FileSourceDirectory
    $maintenance.FileRepositoryDirectory=$FileRepositoryDirectory
    $maintenance.FilePasswordFile=$FilePasswordFile
} elseif (Test-Path (Join-Path $base 'operations/maintenance.json')) {
    $previous = Get-Content -LiteralPath (Join-Path $base 'operations/maintenance.json') -Raw | ConvertFrom-Json
    if ($previous.fileBackup) {
        $maintenance.FileSourceDirectory=$previous.fileBackup.sourceDirectory
        $maintenance.FileRepositoryDirectory=$previous.fileBackup.repositoryDirectory
        $maintenance.FilePasswordFile=$previous.fileBackup.passwordFile
    }
}
if ($ObjectRepositoryDirectory -or $ObjectPasswordFile -or $AcceptObjectDowntime) {
    if (-not ($ObjectRepositoryDirectory -and $ObjectPasswordFile -and $AcceptObjectDowntime)) { throw 'Object repository, password and downtime acknowledgement required.' }
    $maintenance.ObjectRepositoryDirectory=$ObjectRepositoryDirectory
    $maintenance.ObjectPasswordFile=$ObjectPasswordFile
    $maintenance.AcceptObjectDowntime=$true
    $maintenance.ObjectBackupHour=$ObjectBackupHour
} elseif (Test-Path (Join-Path $base 'operations/maintenance.json')) {
    $previous=Get-Content -LiteralPath (Join-Path $base 'operations/maintenance.json') -Raw | ConvertFrom-Json
    if ($previous.objectBackup) {
        $maintenance.ObjectRepositoryDirectory=$previous.objectBackup.repositoryDirectory
        $maintenance.ObjectPasswordFile=$previous.objectBackup.passwordFile
        $maintenance.AcceptObjectDowntime=$true
        $maintenance.ObjectBackupHour=$previous.objectBackup.hour
    }
}
& (Join-Path $PSScriptRoot 'register-desktop-maintenance.ps1') @maintenance
& (Join-Path $PSScriptRoot 'start-desktop-token-maintenance.ps1')
& (Join-Path $PSScriptRoot 'start-desktop-ingress-maintenance.ps1')
& (Join-Path $PSScriptRoot 'prepare-desktop-object-maintenance.ps1')
& (Join-Path $PSScriptRoot 'start-desktop-file-maintenance.ps1')
& (Join-Path $PSScriptRoot 'verify-development.ps1')
& (Join-Path $PSScriptRoot 'verify-desktop-support.ps1')
& (Join-Path $PSScriptRoot 'get-desktop-status.ps1')
Write-Host 'Persistent Desktop services and Docker-owned credential, ingress, database and configured backup maintenance provisioned. No Windows tasks registered.'
$registrationPath=Join-Path $base 'management/registration.json'
if (-not (Test-Path $registrationPath) -or -not (Get-Content -LiteralPath $registrationPath -Raw | ConvertFrom-Json).probeVerifiedAt) { Write-Warning 'Complete Coolify onboarding, management registration and deployment probe.' }
if (-not $maintenance.FileSourceDirectory) { Write-Warning 'File backup scheduling is not configured: supply a protected independent repository and consistent export.' }
if (-not $maintenance.ObjectRepositoryDirectory) { Write-Warning 'Automatic object snapshots not configured: approve independent repository, password and maintenance window.' }
Write-Host 'Owner protocol, deployment, cross-scope and independent recovery acceptance remain required.'
