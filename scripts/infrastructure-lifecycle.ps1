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
