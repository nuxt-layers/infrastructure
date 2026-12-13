. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
. (Join-Path $PSScriptRoot 'desktop-cloudflared-applicability.ps1')
# Shared operator boundary; no operation is performed on import.
function Assert-DesktopInfrastructureEngine {
    foreach ($name in @('DOCKER_HOST','DOCKER_CONTEXT','COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_PROJECT_NAME','COMPOSE_ENV_FILES')) {
        if (Test-Path "Env:$name") { throw "Unset $name before using the infrastructure lifecycle." }
    }
    if ((docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
}
function Get-DesktopInfrastructureRoot { Join-Path $env:LOCALAPPDATA 'NuxtLayers' }
function Get-DesktopLifecycleProjects { @('nuxt-layers-development','nuxt-layers-management','nuxt-layers-support','nuxt-layers-maintenance') }
function Get-DesktopMaintenanceConfiguration {
    $path=Join-Path (Get-DesktopInfrastructureRoot) 'operations/maintenance.json'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw 'Complete installation maintenance configuration required.' }
    $config=Get-Content -Raw -LiteralPath $path | ConvertFrom-Json -AsHashtable
    if (-not $config.imageLock -or -not (Test-Path -LiteralPath $config.imageLock -PathType Leaf)) { throw 'Installed image lock unavailable.' }
    return $config
}
function Get-LocalInfrastructureImageId([string]$Reference) {
    $id=(docker image inspect --format '{{.Id}}' $Reference | Out-String).Trim()
    if ($id -notmatch '^sha256:[0-9a-f]{64}$') { throw 'Invalid image identity.' }
    return $id
}
function Test-InfrastructurePathWithin([string]$Child,[string]$Parent) {
    $c=[IO.Path]::GetFullPath($Child).TrimEnd('\','/')
    $p=[IO.Path]::GetFullPath($Parent).TrimEnd('\','/')
    return $c.Equals($p,[StringComparison]::OrdinalIgnoreCase) -or $c.StartsWith($p+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)
}
function Resolve-IndependentInfrastructureDirectory([string]$Path,[string]$ExcludedRoot) {
    $full=(Resolve-Path -LiteralPath $Path).Path
    $item=Get-Item -LiteralPath $full -Force
    if (-not $item.PSIsContainer -or (Test-InfrastructurePathWithin $full $ExcludedRoot) -or (Test-InfrastructurePathWithin $ExcludedRoot $full)) { throw 'Independent directory must be outside the disposable state tree.' }
    for ($p=$item; $p; $p=$p.Parent) {
        if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Reparse point in independent directory path.' }
    }
    return $full
}
function Assert-CleanDesktopInfrastructure {
    $base=Get-DesktopInfrastructureRoot
    foreach ($name in @('development','management','support','ontology','operations')) {
        if (Test-Path -LiteralPath (Join-Path $base $name)) { throw "Existing installation state: $name. Use explicit retirement or existing-install reconciliation." }
    }
    foreach ($project in (Get-DesktopLifecycleProjects)) {
        $filter="label=com.docker.compose.project=$project"
        if (@(docker ps -aq --filter $filter).Count -or @(docker volume ls -q --filter $filter).Count -or @(docker network ls -q --filter $filter).Count) { throw "Existing $project resources; do not install over them." }
    }
    foreach ($name in @('coolify','nuxt-layers-desktop-ingress-maintenance','nuxt-layers-desktop-temporal-maintenance')) {
        if (@(docker ps -aq --filter "name=^/$name$").Count) { throw "Reserved container name occupied: $name" }
    }
    if (@(docker volume ls --format '{{.Name}}' | Where-Object { $_ -match '^nuxt-layers-(development|management|support|maintenance)_' }).Count) { throw 'Residual reserved volumes exist; reconcile ownership.' }
    if (@(docker network ls --format '{{.Name}}' | Where-Object { $_ -eq 'coolify' -or $_ -match '^nuxt-layers-(development|management|support|maintenance)_' }).Count) { throw 'Residual reserved network exists; reconcile ownership.' }
    if (@(Get-ScheduledTask -TaskName 'NuxtLayers-Desktop-*' -ErrorAction SilentlyContinue).Count) { throw 'Retire legacy maintenance tasks first.' }
}


# The operator is the acceptance authority. A scan alone is not approval.
function Assert-PreparedSecurityReview {
    [CmdletBinding()]
    param(
        [string]$PlanPath,
        [string]$AssessmentPath,
        [switch]$AcceptSecurityReview
    )
    if (-not ($PlanPath -and $AssessmentPath -and $AcceptSecurityReview)) {
        throw 'An exact prepared plan, current security assessment and explicit security review acceptance are required.'
    }
    Assert-DesktopInfrastructureEngine
    $root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $revision=(git -C $root rev-parse HEAD).Trim()
    if ($revision -notmatch '^[a-f0-9]{40}$' -or @(git -C $root status --porcelain).Count) { throw 'Use a clean reviewed repository checkout.' }
    $planPath=(Resolve-Path -LiteralPath $PlanPath).Path
    $assessmentPath=(Resolve-Path -LiteralPath $AssessmentPath).Path
    $plan=Get-Content -LiteralPath $planPath -Raw | ConvertFrom-Json -AsHashtable
    $assessment=Get-Content -LiteralPath $assessmentPath -Raw | ConvertFrom-Json -AsHashtable
    if ($plan.schemaVersion -ne 1 -or $plan.revision -ne $revision -or
        $assessment.schemaVersion -ne 1 -or $assessment.revision -ne $revision -or
        $assessment.preparedPlanHash -ne (Get-FileHash -LiteralPath $planPath -Algorithm SHA256).Hash -or
        $assessment.lockHash -ne $plan.lockHash -or
        $plan.lockHash -ne (Get-FileHash -LiteralPath $plan.imageLock -Algorithm SHA256).Hash -or
        $assessment.state -ne 'scan-complete-review-required' -or $assessment.missingPreparedOntology -ne $false -or $assessment.missingPreparedPostgresBase -ne $false -or $assessment.missingPreparedProviders -ne $false) {
        throw 'Security assessment does not cover this exact prepared plan.'
    }
    $observed=[datetimeoffset]::Parse([string]$assessment.assessedAt)
    $started=[datetimeoffset]::Parse([string]$assessment.startedAt)
    if ($started -gt $observed -or $started -lt [datetimeoffset]::UtcNow.AddHours(-24)) { throw 'Assessment start is outside the reviewed freshness window.' }
    $now=[datetimeoffset]::UtcNow
    if ($observed -lt $now.AddHours(-24) -or $observed -gt $now.AddMinutes(1)) {
        throw 'Security assessment is stale or has an invalid time; reassess and review.'
    }
    $lock=Get-Content -LiteralPath $plan.imageLock -Raw | ConvertFrom-Json -AsHashtable
    $source=Get-Content -LiteralPath (Join-Path $root 'desktop/images.sources.json') -Raw | ConvertFrom-Json -AsHashtable
    $expected=[ordered]@{}
    foreach ($name in @($source.Keys | Where-Object { $_ -like '*_IMAGE' })) {
        if ($lock[$name] -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$' -or
            ($lock[$name] -split '@')[0] -cne $source[$name]) { throw "Reviewed source lock differs: $name" }
    }
    foreach ($name in @($lock.Keys | Where-Object { $_ -like '*_IMAGE' })) {
        if ($name -notmatch '^[A-Z0-9_]+$' -or $lock[$name] -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') { throw "Invalid locked image: $name" }
        $expected[$name]=$lock[$name]
    }
    foreach ($name in @('postgresBase','application','applicationBackup','temporalBackup','coolify','management','ontology')) {
        if ($plan.images[$name] -notmatch '^sha256:[a-f0-9]{64}$') { throw "Prepared identity required: $name" }
        $expected["candidate-$name"]=$plan.images[$name]
    }
    $pgBase=@(Get-Content -LiteralPath (Join-Path $root 'postgres/extensions.lock') |
        Where-Object { $_ -match '^postgres_base=' } |
        ForEach-Object { $_ -replace '^postgres_base=','' })
    if ($pgBase.Count -ne 1 -or $pgBase[0] -notmatch '^postgres:18-bookworm@sha256:[a-f0-9]{64}$') { throw 'Reviewed PostgreSQL base required.' }
    $expected['POSTGRES_BASE']=$pgBase[0]
    $providers=Get-PreparedProviderReferences $plan
    foreach ($name in $providers.Keys) { $expected[$name]=$providers[$name] }
    $buildOnly=Get-DesktopBuildOnlyRoles
    foreach ($name in (@('postgresBase','application','applicationBackup','temporalBackup','coolify','management','ontology') + @($providers.Keys))) {
        $path=Join-Path (Split-Path -Parent $planPath) "$name.build.json"
        if ($plan.buildEvidence[$name] -notmatch '^[a-fA-F0-9]{64}$' -or $plan.buildEvidence[$name] -ne (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash) { throw "Build metadata missing or changed: $name" }
    }
    if ($assessment.images.Count -ne $expected.Count) { throw 'Incomplete security assessment image coverage.' }
    $directory=Split-Path -Parent $assessmentPath
    foreach ($name in $expected.Keys) {
        $items=@($assessment.images | Where-Object { $_.name -ceq $name })
        if ($items.Count -ne 1) { throw "Missing or duplicate assessment: $name" }
        $item=$items[0]
        $role=if ($name -in $buildOnly) {'build-source'} else {'runtime'}
        $isApplicability=$item.state -ceq 'reviewed-not-affected'
        if ($item.reference -cne $expected[$name] -or $item.imageId -ne (Get-LocalInfrastructureImageId $expected[$name]) -or $item.role -ne $role -or
            $item.state -notin @('no-fixable-critical-high-reported','fixable-critical-high','reviewed-not-affected') -or $item.fixableExitCode -notin @(0,2) -or
            ($isApplicability -and ($name -cne 'candidate-coolify' -or $role -cne 'runtime')) -or
            ($role -eq 'runtime' -and -not $isApplicability -and ($item.state -ne 'no-fixable-critical-high-reported' -or $item.fixableExitCode -ne 0))) {
            throw "Assessment failed or image changed: $name"
        }
        $suffixes=@('fixable.txt','cves.sarif.json','spdx.json')
        if ($isApplicability) { $suffixes+=@('openvex.json','effective-fixable.txt') }
        foreach ($suffix in $suffixes) {
            $file="$name.$suffix"
            $path=Join-Path $directory $file
            if ($item.reports[$file] -notmatch '^[a-fA-F0-9]{64}$' -or
                $item.reports[$file] -ne (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash) {
                throw "Security evidence missing or changed: $file"
            }
        }
        if ($isApplicability) { Assert-CloudflaredApplicabilityEvidence $item $directory }
    }
    Write-Host 'Exact image assessment and any approved applicability evidence verified; explicit operator security review acknowledged.'
}
