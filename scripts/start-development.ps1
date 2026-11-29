#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([switch]$AcceptLocalResidualRisk,[switch]$ActivateDatabaseRecovery,[switch]$ActivateTemporalSecurity)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
& (Join-Path $PSScriptRoot 'setup-local-windows.ps1')
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$project = 'nuxt-layers-development'
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT) { throw 'Unset Docker context overrides first.' }
if ((docker context show).Trim() -ne 'desktop-linux') { throw 'Select Docker Desktop Linux context first: docker context use desktop-linux' }
if ((docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop engine required.' }
if (-not $AcceptLocalResidualRisk) { throw 'First review local security limitations in docs/DEVELOPMENT.md; explicit -AcceptLocalResidualRisk required.' }
foreach ($name in @('DOCKER_HOST','DOCKER_CONTEXT','COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_PROJECT_NAME','LOCAL_CONFIG_DIR','SEAWEFS_IMAGE','MAILPIT_IMAGE','H1_MIGRATION','H1_EXECUTION','H1_VISIBILITY')) {
    if (Test-Path "Env:$name") { throw "Unset $name before provisioning." }
}
function Invoke-Docker { & docker @args }
function New-Secret { [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant() }
$existingVolumes = @(docker volume ls --filter "label=com.docker.compose.project=$project" --format '{{.Name}}')
if (-not (Test-Path $dir) -and $existingVolumes.Count) { throw 'Existing project volumes without credentials; recover configuration first.' }
if (-not (Test-Path $dir)) {
    $null = New-Item -ItemType Directory -Path $dir
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    & icacls $dir /inheritance:r /grant:r "*$($sid):(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    $null = New-Item -ItemType Directory -Path (Join-Path $dir 'dynamicconfig'),(Join-Path $dir 'state')
    foreach ($name in @('app-password','temporal-password')) { Set-Content -LiteralPath (Join-Path $dir $name) -Value (New-Secret) -Encoding utf8 -NoNewline }
    Copy-Item (Join-Path $root 'temporal/hardened/provision.sql') (Join-Path $dir 'provision.sql')
    Copy-Item (Join-Path $root 'temporal/dynamicconfig/development-sql.yaml') (Join-Path $dir 'dynamicconfig/development-sql.yaml')
    @{identities=@(@{name='local_operator';credentials=@(@{accessKey=(New-Secret);secretKey=(New-Secret)});actions=@('Admin','Read','Write','List','Tagging')})} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $dir 's3.json') -Encoding utf8
    @("LOCAL_CONFIG_DIR='$($dir.Replace('\','/'))'",'SEAWEFS_IMAGE=chrislusf/seaweedfs:latest@sha256:7ca46aeae2f223b37e5d91593c17ab37738eec6df6ab69b48a0487f7643342b9','MAILPIT_IMAGE=axllent/mailpit:latest@sha256:23a2ef85bc50853ab3093645d1d64679afd8887e89da5e48a88940c172591a4e',"H1_MIGRATION=$(New-Secret)","H1_EXECUTION=$(New-Secret)","H1_VISIBILITY=$(New-Secret)") | Set-Content -LiteralPath (Join-Path $dir 'development.env') -Encoding utf8
}
foreach ($name in @('app-password','temporal-password','provision.sql','s3.json','development.env','dynamicconfig/development-sql.yaml','state')) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir $name))) { throw 'Incomplete protected configuration; reconcile without regenerating credentials.' }
}
$compose = @('compose','--project-name',$project,'--env-file',(Join-Path $dir 'development.env'),'-f',(Join-Path $root 'hosting/compose.local.yaml'))
$recoveryFile = Join-Path $dir 'database-recovery.env'
$recoveryMarker = Join-Path $dir 'state/database-recovery-enabled'
$recovery = Test-Path -LiteralPath $recoveryFile
if ($recovery -and -not $ActivateDatabaseRecovery -and -not (Test-Path $recoveryMarker)) { throw 'Prepared recovery configuration requires explicit -ActivateDatabaseRecovery during maintenance.' }
if ((Test-Path $recoveryMarker) -and -not $recovery) { throw 'Recovery configuration missing; refusing to remove WAL archiving.' }
if ($ActivateDatabaseRecovery -and -not $recovery) { throw 'Prepare protected database recovery configuration first.' }
foreach ($name in @('PGBACKREST_VERSION','APP_BACKUP_SECRET','TEMPORAL_BACKUP_SECRET','APP_BACKUP_DIR','TEMPORAL_BACKUP_DIR')) {
    if (Test-Path "Env:$name") { throw "Unset $name before provisioning." }
}
if ($recovery) {
    $compose += @('--env-file',$recoveryFile,'-f',(Join-Path $root 'desktop/compose.database-backup.yaml'))
}
$securityFile = Join-Path $dir 'temporal-security.env'
$securityMarker = Join-Path $dir 'state/temporal-security-enabled'
$security = Test-Path -LiteralPath $securityFile
if ((Test-Path $securityMarker) -and -not $security) { throw 'Temporal security configuration missing; refusing plaintext fallback.' }
if ($security -and -not $ActivateTemporalSecurity -and -not (Test-Path $securityMarker)) { throw 'Explicit Temporal security activation required.' }
if ($ActivateTemporalSecurity -and -not $security) { throw 'Prepare Temporal security first.' }
foreach ($name in @('DESKTOP_TEMPORAL_PUBLIC_DIR','DESKTOP_TEMPORAL_SERVER_DIR')) {
    if (Test-Path "Env:$name") { throw "Unset $name before provisioning." }
}
if ($security) {
    $compose += @('--env-file',$securityFile,'-f',(Join-Path $root 'desktop/compose.temporal-security.yaml'))
}
# Validate rendered bindings without displaying interpolated credentials.
$rendered = (Invoke-Docker @compose config --format json | Out-String) | ConvertFrom-Json -AsHashtable
$expected = @{ 'postgres-app'=@(5432); 'postgres-temporal'=@(); temporal=@(7233); seaweedfs=@(8333); mailpit=@(1025,8025) }
if ($security) { $expected.jwks = @() }
if (Compare-Object @($expected.Keys | Sort-Object) @($rendered.services.Keys | Sort-Object)) { throw 'Unexpected service set.' }
if (-not $rendered.networks.persistence.internal) { throw 'Temporal persistence network must be internal.' }
foreach ($name in $expected.Keys) {
    $service = $rendered.services[$name]
    if ($service.privileged -or $service.network_mode -eq 'host' -or $service.devices -or $service.restart -ne 'unless-stopped') { throw "Unsafe service configuration: $name" }
    $ports = @($service.ports | Where-Object { $_ })
    foreach ($p in $ports) {
        if ($p.host_ip -ne '127.0.0.1' -or $p.protocol -ne 'tcp' -or "$($p.target)" -ne "$($p.published)") { throw "Unsafe binding: $name" }
    }
    if ($ports.Count -ne $expected[$name].Count -or ($ports.Count -and (Compare-Object @($ports.target | Sort-Object) @($expected[$name] | Sort-Object)))) { throw "Unexpected ports: $name" }
    if ($name -ne 'postgres-app' -and -not ($recovery -and $name -eq 'postgres-temporal') -and $service.image -notmatch '@sha256:[a-f0-9]{64}$') { throw "Unpinned image: $name" }
}
if ($recovery) {
    foreach ($name in @('postgres-app','postgres-temporal')) {
        $service = $rendered.services[$name]
        $mount = @($service.volumes | Where-Object target -eq '/backup')
        if ($mount.Count -ne 1 -or $mount[0].type -ne 'bind' -or $mount[0].read_only) { throw "Invalid backup mount: $name" }
        if (-not (Test-Path -LiteralPath $mount[0].source -PathType Container)) { throw "Backup destination unavailable: $name" }
        if ($service.command -notcontains 'archive_mode=on') { throw "Archive mode not enabled: $name" }
    }
}
Remove-Variable rendered
# Do not silently replace existing image or data; explicit rebuild is separate.
$imageIds = @(docker image ls --filter 'reference=nuxt-layers/postgres-extended:pg18-dev' --format '{{.ID}}')
if (-not $imageIds.Count) { Invoke-Docker build -t nuxt-layers/postgres-extended:pg18-dev (Join-Path $root 'postgres') }
& (Join-Path $PSScriptRoot 'verify-development.ps1') -PolicyOnly
if ((Test-Path (Join-Path $dir 'state/temporal-ready')) -and 'nuxt-layers-development_temporal_data' -notin $existingVolumes) { throw 'Temporal marker exists without its data volume; reconcile before startup.' }
if ($recovery) {
    if ($ActivateDatabaseRecovery) {
        Invoke-Docker @compose build postgres-app postgres-temporal
        # Persist the selected profile before changing containers; never silently fall back.
        if (-not (Test-Path $recoveryMarker)) { New-Item -ItemType File -Path $recoveryMarker | Out-Null }
    }
    foreach ($image in @('nuxt-layers/desktop-app-recovery:local','nuxt-layers/desktop-temporal-recovery:local')) {
        Invoke-Docker image inspect --format '{{.Id}}' $image | Out-Null
    }
    Invoke-Docker @compose up -d --no-build --wait postgres-app postgres-temporal
    foreach ($name in @('postgres-app','postgres-temporal')) {
        Invoke-Docker @compose exec -T -u postgres $name pgbackrest --stanza=desktop stanza-create
        Invoke-Docker @compose exec -T -u postgres $name pgbackrest --stanza=desktop check
    }
} else {
    # Also refuse legacy base-only startup if an operator previously applied the overlay by hand.
    foreach ($id in @(docker ps -aq --filter "label=com.docker.compose.project=$project")) {
        $backup = docker inspect --format '{{range .Mounts}}{{if eq .Destination "/backup"}}backup{{end}}{{end}}' $id
        if ($backup -eq 'backup') { throw 'Existing recovery mount detected; reconcile protected recovery configuration first.' }
    }
    Invoke-Docker @compose up -d --wait postgres-app postgres-temporal
}
if ($security) {
    if (-not (Test-Path $securityMarker)) { New-Item -ItemType File -Path $securityMarker | Out-Null }
    Invoke-Docker @compose up -d --wait jwks
}
Invoke-Docker @compose up -d temporal seaweedfs mailpit
& (Join-Path $PSScriptRoot 'initialise-development-temporal.ps1') -ConfigDirectory $dir
& (Join-Path $PSScriptRoot 'verify-development.ps1')
Invoke-Docker @compose ps
Write-Host 'Development containers started. Verify frontend and consumer readiness; no production acceptance claimed.'
