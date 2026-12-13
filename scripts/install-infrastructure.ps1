#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [ValidateSet('Prepare','Assess','Install')][string]$Stage='Prepare',
    [string]$PreparedPlan,
    [string]$SecurityAssessment,
    [switch]$AcceptSecurityReview,
    [string]$DatabaseBackupRoot,
    [string]$RecoveryKeyDirectory,
    [switch]$ConfirmIndependentRecoveryCustody,
    [switch]$AcceptLocalResidualRisk,
    [switch]$AcceptManagementAuthority,
    [switch]$AcceptDatabaseRestart,
    [switch]$AcceptReviewedDependencies,
    [string]$FileSourceDirectory,
    [string]$FileRepositoryDirectory,
    [string]$FilePasswordFile,
    [string]$ObjectRepositoryDirectory,
    [string]$ObjectPasswordFile,
    [switch]$AcceptObjectDowntime,
    [ValidateRange(0,23)][int]$ObjectBackupHour=3
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
Assert-DesktopInfrastructureEngine
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$revision=(git -C $root rev-parse HEAD).Trim()
if ($revision -notmatch '^[a-f0-9]{40}$' -or @(git -C $root status --porcelain).Count) { throw 'Use a clean reviewed repository checkout.' }
$base=Get-DesktopInfrastructureRoot
$generation=Join-Path $base "dependencies/install-$revision"
New-Item -ItemType Directory -Force -Path $generation | Out-Null
$guard=[IO.File]::Open((Join-Path $generation 'lifecycle.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $planPath=Join-Path $generation 'prepared.json'
    if ($Stage -eq 'Assess') {
        $assessmentPlan=if ($PreparedPlan) { $PreparedPlan } else { $planPath }
        & (Join-Path $PSScriptRoot 'assess-desktop-security.ps1') -PreparedPlan $assessmentPlan
        return
    }
    $candidateBase="nuxt-layers/postgres-extended:clean-$revision"
    $candidateApp="nuxt-layers/desktop-app-backrest:clean-$revision"
    $candidateTemporal="nuxt-layers/desktop-temporal-backrest:clean-$revision"
    $candidateCoolify="nuxt-layers/desktop-coolify:clean-$revision"
    $candidateManagement="nuxt-layers/desktop-management:clean-$revision"
    $candidateOntology="nuxt-layers/desktop-ontology:clean-$revision"
    if ($Stage -eq 'Prepare') {
        $deps=& (Join-Path $PSScriptRoot 'prepare-desktop-dependencies.ps1')
        $lock=Get-Content -Raw -LiteralPath $deps.ImageLock | ConvertFrom-Json -AsHashtable
        foreach ($key in @('TEMPORAL_SERVER_IMAGE','TEMPORAL_ADMIN_IMAGE','SEAWEFS_IMAGE','MAILPIT_IMAGE','COOLIFY_IMAGE','COOLIFY_POSTGRES_IMAGE','COOLIFY_REDIS_IMAGE','TRAEFIK_IMAGE','COREDNS_IMAGE','RESTIC_IMAGE','DOCKER_CLI_IMAGE','MANAGEMENT_BASE_IMAGE','NGINX_IMAGE','MAINTENANCE_IMAGE')) {
            if ($lock[$key] -notmatch '@sha256:[a-f0-9]{64}$') { throw "Reviewed digest required: $key" }
        }
        if (Test-Path -LiteralPath $planPath) {
            $existing=Get-Content -Raw -LiteralPath $planPath | ConvertFrom-Json -AsHashtable
            if ($existing.revision -ne $revision -or $existing.lockHash -ne (Get-FileHash -LiteralPath $deps.ImageLock -Algorithm SHA256).Hash -or
                (Get-LocalInfrastructureImageId $candidateBase) -ne $existing.images.application -or (Get-LocalInfrastructureImageId $candidateApp) -ne $existing.images.applicationBackup -or (Get-LocalInfrastructureImageId $candidateTemporal) -ne $existing.images.temporalBackup) { throw 'Prepared candidate changed; preserve evidence and reconcile explicitly.' }
            if ((Get-LocalInfrastructureImageId $candidateCoolify) -ne $existing.images.coolify -or (Get-LocalInfrastructureImageId $candidateManagement) -ne $existing.images.management) { throw 'Prepared management images changed.' }
            if ((Get-LocalInfrastructureImageId $candidateOntology) -ne $existing.images.ontology) { throw 'Prepared ontology image changed.' }
            Write-Host "Prepared candidate already available: $planPath"
            $existing | ConvertTo-Json -Depth 6
            & (Join-Path $PSScriptRoot 'assess-desktop-security.ps1') -PreparedPlan $planPath
            return
        }
        foreach ($name in $lock.Keys) {
            if ($name -like '*_IMAGE') { docker pull $lock[$name] | Out-Host }
        }
        # Attestations must survive local export; never switch the engine's image store automatically.
        if ((docker info --format '{{json .DriverStatus}}' | Out-String) -notmatch 'io.containerd.snapshotter.v1') {
            throw 'An active containerd image store is required for local build attestations; reconcile existing installation visibility before changing engine settings.'
        }
        $pgBase=(Get-Content -LiteralPath (Join-Path $root 'postgres/extensions.lock') | Where-Object {$_ -match '^postgres_base='}) -replace '^postgres_base=',''
        if ($pgBase -notmatch '^postgres:18-bookworm@sha256:[a-f0-9]{64}        docker build --sbom=true --provenance=mode=min --metadata-file (Join-Path $generation 'application.build.json') --build-arg "POSTGRES_BASE=$pgBase" -t $candidateBase (Join-Path $root 'postgres') | Out-Host
        docker build --sbom=true --provenance=mode=min --metadata-file (Join-Path $generation 'applicationBackup.build.json') --build-arg "POSTGRES_BASE=$candidateBase" --build-arg "PGBACKREST_VERSION=$($deps.PgBackRestVersion)" -t $candidateApp (Join-Path $root 'desktop/backup') | Out-Host
        docker build --sbom=true --provenance=mode=min --metadata-file (Join-Path $generation 'temporalBackup.build.json') --build-arg "POSTGRES_BASE=$pgBase" --build-arg "PGBACKREST_VERSION=$($deps.PgBackRestVersion)" -t $candidateTemporal (Join-Path $root 'desktop/backup') | Out-Host
        docker build --sbom=true --provenance=mode=min --metadata-file (Join-Path $generation 'coolify.build.json') --build-arg "COOLIFY_BASE=$($lock.COOLIFY_IMAGE)" -t $candidateCoolify (Join-Path $root 'desktop/coolify') | Out-Host
        docker build --sbom=true --provenance=mode=min --metadata-file (Join-Path $generation 'management.build.json') --build-arg "CLI_IMAGE=$($lock.DOCKER_CLI_IMAGE)" --build-arg "MANAGEMENT_BASE=$($lock.MANAGEMENT_BASE_IMAGE)" -t $candidateManagement (Join-Path $root 'desktop/management') | Out-Host
        & (Join-Path $PSScriptRoot 'build-desktop-ontology-image.ps1') -ImageLock $deps.ImageLock -JenaArchive $deps.JenaArchive -ImageTag $candidateOntology -ContextRoot $generation -MetadataFile (Join-Path $generation 'ontology.build.json')
        $plan=[ordered]@{
            schemaVersion=1;revision=$revision;preparedAt=[datetimeoffset]::UtcNow.ToString('o')
            imageLock=$deps.ImageLock;lockHash=(Get-FileHash -LiteralPath $deps.ImageLock -Algorithm SHA256).Hash
            jenaArchive=$deps.JenaArchive;pgBackRestVersion=$deps.PgBackRestVersion
            images=@{application=(Get-LocalInfrastructureImageId $candidateBase);applicationBackup=(Get-LocalInfrastructureImageId $candidateApp);temporalBackup=(Get-LocalInfrastructureImageId $candidateTemporal);coolify=(Get-LocalInfrastructureImageId $candidateCoolify);management=(Get-LocalInfrastructureImageId $candidateManagement);ontology=(Get-LocalInfrastructureImageId $candidateOntology)}
            qualification='Prepared image identities only; review actual dependency closure, provenance, security and compatibility before installation.'
        }
        $plan | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath "$planPath.next" -Encoding utf8
        [IO.File]::Move("$planPath.next",$planPath)
        Write-Host "Prepared plan: $planPath"
        $plan | ConvertTo-Json -Depth 6
        & (Join-Path $PSScriptRoot 'assess-desktop-security.ps1') -PreparedPlan $planPath
        return
    }
    if (-not ($AcceptReviewedDependencies -and $AcceptLocalResidualRisk -and $AcceptManagementAuthority -and $AcceptDatabaseRestart -and $ConfirmIndependentRecoveryCustody)) { throw 'Explicit dependency, local security, management, database restart and recovery custody approvals required.' }
    if (-not $DatabaseBackupRoot -or -not $RecoveryKeyDirectory) { throw 'Supply separate existing independent backup and recovery-key directories.' }
    if ($PreparedPlan -and (Resolve-Path -LiteralPath $PreparedPlan).Path -ne (Resolve-Path -LiteralPath $planPath).Path) { throw 'Use the prepared plan for this exact reviewed checkout.' }
    $plan=Get-Content -Raw -LiteralPath $planPath | ConvertFrom-Json -AsHashtable
    if ($plan.revision -ne $revision -or $plan.lockHash -ne (Get-FileHash -LiteralPath $plan.imageLock -Algorithm SHA256).Hash -or
        (Get-LocalInfrastructureImageId $candidateBase) -ne $plan.images.application -or (Get-LocalInfrastructureImageId $candidateApp) -ne $plan.images.applicationBackup -or (Get-LocalInfrastructureImageId $candidateTemporal) -ne $plan.images.temporalBackup) { throw 'Exact reviewed candidate is not available.' }
    if ((Get-LocalInfrastructureImageId $candidateCoolify) -ne $plan.images.coolify -or (Get-LocalInfrastructureImageId $candidateManagement) -ne $plan.images.management) { throw 'Exact reviewed management images not available.' }
    if ((Get-LocalInfrastructureImageId $candidateOntology) -ne $plan.images.ontology) { throw 'Exact reviewed ontology image not available.' }
    Assert-PreparedSecurityReview -PlanPath $planPath -AssessmentPath $SecurityAssessment -AcceptSecurityReview:$AcceptSecurityReview
    # Fail closed on findings or an unavailable scanner before any installation mutation.
    & (Join-Path $PSScriptRoot 'assess-desktop-security.ps1') -PreparedPlan $planPath
    Assert-CleanDesktopInfrastructure
    $repo=Resolve-IndependentInfrastructureDirectory $DatabaseBackupRoot $base
    $keys=Resolve-IndependentInfrastructureDirectory $RecoveryKeyDirectory $base
    if ((Test-InfrastructurePathWithin $repo $keys) -or (Test-InfrastructurePathWithin $keys $repo) -or
        @(Get-ChildItem -LiteralPath $repo -Force).Count -or @(Get-ChildItem -LiteralPath $keys -Force).Count) { throw 'Separate empty database backup and recovery-key directories required; never reuse another installation repository.' }
    if ([IO.Path]::GetPathRoot($repo) -eq [IO.Path]::GetPathRoot($base)) { Write-Warning 'Same-drive storage is not disaster recovery. Independent physical custody remains your responsibility.' }
    if (($FileSourceDirectory -or $FileRepositoryDirectory -or $FilePasswordFile) -and -not ($FileSourceDirectory -and $FileRepositoryDirectory -and $FilePasswordFile)) { throw 'Supply all file recovery paths or none.' }
    if (($ObjectRepositoryDirectory -or $ObjectPasswordFile -or $AcceptObjectDowntime) -and -not ($ObjectRepositoryDirectory -and $ObjectPasswordFile -and $AcceptObjectDowntime)) { throw 'Supply all object recovery inputs or none.' }
    $tags=@{'nuxt-layers/postgres-extended:pg18-dev'=$plan.images.application;'nuxt-layers/desktop-app-backrest:local'=$plan.images.applicationBackup;'nuxt-layers/desktop-temporal-backrest:local'=$plan.images.temporalBackup;'nuxt-layers/desktop-coolify:local'=$plan.images.coolify;'nuxt-layers/desktop-management:local'=$plan.images.management;'nuxt-layers/desktop-ontology:local'=$plan.images.ontology}
    foreach ($tag in $tags.Keys) {
        if (@(docker image ls --filter "reference=$tag" --format '{{.ID}}').Count) {
            $previous=Get-LocalInfrastructureImageId $tag
            if ($previous -ne $tags[$tag]) {
                $repository=($tag -split ':')[0]
                docker image tag $previous ($repository+':previous-'+$previous.Substring(7,12))
            }
        }
        docker image tag $tags[$tag] $tag
    }
    $arguments=@{
        ImageLock=$plan.imageLock;PgBackRestVersion=$plan.pgBackRestVersion;JenaArchive=$plan.jenaArchive
        DatabaseBackupRoot=$repo;RecoveryKeyDirectory=$keys;PreparedDatabaseImages=$plan.images
        AcceptLocalResidualRisk=$true;AcceptManagementAuthority=$true;AcceptDatabaseRestart=$true
    }
    if ($FileSourceDirectory) {
        $arguments.FileSourceDirectory=$FileSourceDirectory;$arguments.FileRepositoryDirectory=$FileRepositoryDirectory;$arguments.FilePasswordFile=$FilePasswordFile
    }
    if ($ObjectRepositoryDirectory) {
        $arguments.ObjectRepositoryDirectory=$ObjectRepositoryDirectory;$arguments.ObjectPasswordFile=$ObjectPasswordFile;$arguments.AcceptObjectDowntime=$true;$arguments.ObjectBackupHour=$ObjectBackupHour
    }
    $intent=Join-Path $generation 'installation-pending.json'
    if (Test-Path -LiteralPath $intent) { throw 'An earlier installation attempt needs explicit reconciliation; retain all evidence.' }
    @{revision=$revision;startedAt=[datetimeoffset]::UtcNow.ToString('o');plan=$planPath} | ConvertTo-Json | Set-Content -LiteralPath $intent -Encoding utf8
    & (Join-Path $PSScriptRoot 'start-desktop-stack.ps1') @arguments
    $record=[ordered]@{schemaVersion=1;revision=$revision;preparedPlan=$planPath;installedAt=[datetimeoffset]::UtcNow.ToString('o');imageLock=$plan.imageLock;images=$plan.images;state='provisioned-not-accepted'}
    $record | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $base 'operations/installation.json') -Encoding utf8
    Remove-Item -LiteralPath $intent
    Write-Host 'Clean candidate provisioned. Complete Coolify onboarding, recovery profiles and verification before acceptance.'
} finally { $guard.Dispose() }
) { throw 'Reviewed PostgreSQL base required.' }
        docker pull $pgBase | Out-Host
        # Unique candidate tags; do not retag an active installation.
        docker build --sbom=true --provenance=mode=min --metadata-file (Join-Path $generation 'application.build.json') -t $candidateBase (Join-Path $root 'postgres') | Out-Host
        docker build --sbom=true --provenance=mode=min --metadata-file (Join-Path $generation 'applicationBackup.build.json') --build-arg "POSTGRES_BASE=$candidateBase" --build-arg "PGBACKREST_VERSION=$($deps.PgBackRestVersion)" -t $candidateApp (Join-Path $root 'desktop/backup') | Out-Host
        docker build --sbom=true --provenance=mode=min --metadata-file (Join-Path $generation 'temporalBackup.build.json') --build-arg "POSTGRES_BASE=$pgBase" --build-arg "PGBACKREST_VERSION=$($deps.PgBackRestVersion)" -t $candidateTemporal (Join-Path $root 'desktop/backup') | Out-Host
        docker build --sbom=true --provenance=mode=min --metadata-file (Join-Path $generation 'coolify.build.json') --build-arg "COOLIFY_BASE=$($lock.COOLIFY_IMAGE)" -t $candidateCoolify (Join-Path $root 'desktop/coolify') | Out-Host
        docker build --sbom=true --provenance=mode=min --metadata-file (Join-Path $generation 'management.build.json') --build-arg "CLI_IMAGE=$($lock.DOCKER_CLI_IMAGE)" --build-arg "MANAGEMENT_BASE=$($lock.MANAGEMENT_BASE_IMAGE)" -t $candidateManagement (Join-Path $root 'desktop/management') | Out-Host
        & (Join-Path $PSScriptRoot 'build-desktop-ontology-image.ps1') -ImageLock $deps.ImageLock -JenaArchive $deps.JenaArchive -ImageTag $candidateOntology -ContextRoot $generation -MetadataFile (Join-Path $generation 'ontology.build.json')
        $plan=[ordered]@{
            schemaVersion=1;revision=$revision;preparedAt=[datetimeoffset]::UtcNow.ToString('o')
            imageLock=$deps.ImageLock;lockHash=(Get-FileHash -LiteralPath $deps.ImageLock -Algorithm SHA256).Hash
            jenaArchive=$deps.JenaArchive;pgBackRestVersion=$deps.PgBackRestVersion
            images=@{application=(Get-LocalInfrastructureImageId $candidateBase);applicationBackup=(Get-LocalInfrastructureImageId $candidateApp);temporalBackup=(Get-LocalInfrastructureImageId $candidateTemporal);coolify=(Get-LocalInfrastructureImageId $candidateCoolify);management=(Get-LocalInfrastructureImageId $candidateManagement);ontology=(Get-LocalInfrastructureImageId $candidateOntology)}
            qualification='Prepared image identities only; review actual dependency closure, provenance, security and compatibility before installation.'
        }
        $plan | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath "$planPath.next" -Encoding utf8
        [IO.File]::Move("$planPath.next",$planPath)
        Write-Host "Prepared plan: $planPath"
        $plan | ConvertTo-Json -Depth 6
        & (Join-Path $PSScriptRoot 'assess-desktop-security.ps1') -PreparedPlan $planPath
        return
    }
    if (-not ($AcceptReviewedDependencies -and $AcceptLocalResidualRisk -and $AcceptManagementAuthority -and $AcceptDatabaseRestart -and $ConfirmIndependentRecoveryCustody)) { throw 'Explicit dependency, local security, management, database restart and recovery custody approvals required.' }
    if (-not $DatabaseBackupRoot -or -not $RecoveryKeyDirectory) { throw 'Supply separate existing independent backup and recovery-key directories.' }
    if ($PreparedPlan -and (Resolve-Path -LiteralPath $PreparedPlan).Path -ne (Resolve-Path -LiteralPath $planPath).Path) { throw 'Use the prepared plan for this exact reviewed checkout.' }
    $plan=Get-Content -Raw -LiteralPath $planPath | ConvertFrom-Json -AsHashtable
    if ($plan.revision -ne $revision -or $plan.lockHash -ne (Get-FileHash -LiteralPath $plan.imageLock -Algorithm SHA256).Hash -or
        (Get-LocalInfrastructureImageId $candidateBase) -ne $plan.images.application -or (Get-LocalInfrastructureImageId $candidateApp) -ne $plan.images.applicationBackup -or (Get-LocalInfrastructureImageId $candidateTemporal) -ne $plan.images.temporalBackup) { throw 'Exact reviewed candidate is not available.' }
    if ((Get-LocalInfrastructureImageId $candidateCoolify) -ne $plan.images.coolify -or (Get-LocalInfrastructureImageId $candidateManagement) -ne $plan.images.management) { throw 'Exact reviewed management images not available.' }
    if ((Get-LocalInfrastructureImageId $candidateOntology) -ne $plan.images.ontology) { throw 'Exact reviewed ontology image not available.' }
    # Fail closed on findings or an unavailable scanner before any installation mutation.
    & (Join-Path $PSScriptRoot 'assess-desktop-security.ps1') -PreparedPlan $planPath
    Assert-CleanDesktopInfrastructure
    $repo=Resolve-IndependentInfrastructureDirectory $DatabaseBackupRoot $base
    $keys=Resolve-IndependentInfrastructureDirectory $RecoveryKeyDirectory $base
    if ((Test-InfrastructurePathWithin $repo $keys) -or (Test-InfrastructurePathWithin $keys $repo) -or
        @(Get-ChildItem -LiteralPath $repo -Force).Count -or @(Get-ChildItem -LiteralPath $keys -Force).Count) { throw 'Separate empty database backup and recovery-key directories required; never reuse another installation repository.' }
    if ([IO.Path]::GetPathRoot($repo) -eq [IO.Path]::GetPathRoot($base)) { Write-Warning 'Same-drive storage is not disaster recovery. Independent physical custody remains your responsibility.' }
    if (($FileSourceDirectory -or $FileRepositoryDirectory -or $FilePasswordFile) -and -not ($FileSourceDirectory -and $FileRepositoryDirectory -and $FilePasswordFile)) { throw 'Supply all file recovery paths or none.' }
    if (($ObjectRepositoryDirectory -or $ObjectPasswordFile -or $AcceptObjectDowntime) -and -not ($ObjectRepositoryDirectory -and $ObjectPasswordFile -and $AcceptObjectDowntime)) { throw 'Supply all object recovery inputs or none.' }
    $tags=@{'nuxt-layers/postgres-extended:pg18-dev'=$plan.images.application;'nuxt-layers/desktop-app-backrest:local'=$plan.images.applicationBackup;'nuxt-layers/desktop-temporal-backrest:local'=$plan.images.temporalBackup;'nuxt-layers/desktop-coolify:local'=$plan.images.coolify;'nuxt-layers/desktop-management:local'=$plan.images.management;'nuxt-layers/desktop-ontology:local'=$plan.images.ontology}
    foreach ($tag in $tags.Keys) {
        if (@(docker image ls --filter "reference=$tag" --format '{{.ID}}').Count) {
            $previous=Get-LocalInfrastructureImageId $tag
            if ($previous -ne $tags[$tag]) {
                $repository=($tag -split ':')[0]
                docker image tag $previous ($repository+':previous-'+$previous.Substring(7,12))
            }
        }
        docker image tag $tags[$tag] $tag
    }
    $arguments=@{
        ImageLock=$plan.imageLock;PgBackRestVersion=$plan.pgBackRestVersion;JenaArchive=$plan.jenaArchive
        DatabaseBackupRoot=$repo;RecoveryKeyDirectory=$keys;PreparedDatabaseImages=$plan.images
        AcceptLocalResidualRisk=$true;AcceptManagementAuthority=$true;AcceptDatabaseRestart=$true
    }
    if ($FileSourceDirectory) {
        $arguments.FileSourceDirectory=$FileSourceDirectory;$arguments.FileRepositoryDirectory=$FileRepositoryDirectory;$arguments.FilePasswordFile=$FilePasswordFile
    }
    if ($ObjectRepositoryDirectory) {
        $arguments.ObjectRepositoryDirectory=$ObjectRepositoryDirectory;$arguments.ObjectPasswordFile=$ObjectPasswordFile;$arguments.AcceptObjectDowntime=$true;$arguments.ObjectBackupHour=$ObjectBackupHour
    }
    $intent=Join-Path $generation 'installation-pending.json'
    if (Test-Path -LiteralPath $intent) { throw 'An earlier installation attempt needs explicit reconciliation; retain all evidence.' }
    @{revision=$revision;startedAt=[datetimeoffset]::UtcNow.ToString('o');plan=$planPath} | ConvertTo-Json | Set-Content -LiteralPath $intent -Encoding utf8
    & (Join-Path $PSScriptRoot 'start-desktop-stack.ps1') @arguments
    $record=[ordered]@{schemaVersion=1;revision=$revision;preparedPlan=$planPath;installedAt=[datetimeoffset]::UtcNow.ToString('o');imageLock=$plan.imageLock;images=$plan.images;state='provisioned-not-accepted'}
    $record | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $base 'operations/installation.json') -Encoding utf8
    Remove-Item -LiteralPath $intent
    Write-Host 'Clean candidate provisioned. Complete Coolify onboarding, recovery profiles and verification before acceptance.'
} finally { $guard.Dispose() }
