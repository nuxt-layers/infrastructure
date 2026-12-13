#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([switch]$AcceptLocalResidualRisk,[string]$ImageLock,[System.Collections.IDictionary]$PreparedDatabaseImages)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
& (Join-Path $PSScriptRoot 'setup-local-windows.ps1')
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$project = 'nuxt-layers-development'
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
if (Test-Path -LiteralPath (Join-Path $dir 'application-upgrade-pending.json')) { throw 'Application upgrade recovery is pending. Do not recreate or retag the database; review DESKTOP-UPGRADE.md.' }
if ((docker context show).Trim() -ne 'desktop-linux') { throw 'Select Docker Desktop Linux context first: docker context use desktop-linux' }
if ((docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop engine required.' }
if (-not $AcceptLocalResidualRisk) { throw 'First review local security limitations in docs/DEVELOPMENT.md; explicit -AcceptLocalResidualRisk required.' }
foreach ($name in @('DOCKER_HOST','DOCKER_CONTEXT','COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_PROJECT_NAME','LOCAL_CONFIG_DIR','TEMPORAL_POSTGRES_IMAGE','SEAWEFS_IMAGE','MAILPIT_IMAGE','H1_MIGRATION','H1_EXECUTION','H1_VISIBILITY')) {
    if (Test-Path "Env:$name") { throw "Unset $name before provisioning." }
}
function Invoke-Docker { & docker @args }
function New-Secret { [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant() }
$existingVolumes = @(docker volume ls --filter "label=com.docker.compose.project=$project" --format '{{.Name}}')
if (-not (Test-Path $dir) -and $existingVolumes.Count) { throw 'Existing project volumes without credentials; recover configuration first.' }
$selected=$null
if ($ImageLock) { $selected=Get-Content -Raw -LiteralPath $ImageLock | ConvertFrom-Json -AsHashtable }
if (-not (Test-Path $dir)) {
    # Fresh lifecycle selections must be complete and immutable. Retain legacy
    # direct startup only where the previous lock lacks a current server.
    if ($selected -and $selected.TEMPORAL_SERVER_IMAGE) {
        foreach ($key in @('TEMPORAL_SERVER_IMAGE','SEAWEFS_IMAGE','MAILPIT_IMAGE')) {
            Assert-DesktopRuntimeImage $selected[$key] $key
        }
        Assert-DesktopRuntimeImage $selected.NGINX_IMAGE 'NGINX_IMAGE' 'nginx:1.30.9-alpine'
        if (-not $PreparedDatabaseImages -or (docker image inspect nuxt-layers/postgres-extended:pg18-dev --format '{{.Id}}').Trim() -ne $PreparedDatabaseImages.application) { throw 'Fresh current profile requires the prepared application image; use install-infrastructure.ps1.' }
        if ($PreparedDatabaseImages.postgresBase -notmatch '^sha256:[a-f0-9]{64}$' -or (docker image inspect nuxt-layers/postgres-base:local --format '{{.Id}}').Trim() -ne $PreparedDatabaseImages.postgresBase) { throw 'Prepared PostgreSQL base required for initial Temporal database.' }
        Assert-DesktopRuntimeImage $selected.TEMPORAL_SERVER_IMAGE 'TEMPORAL_SERVER_IMAGE' 'temporalio/server:1.32.3'
        Assert-DesktopRuntimeImage $selected.TEMPORAL_ADMIN_IMAGE 'TEMPORAL_ADMIN_IMAGE' 'temporalio/admin-tools:1.32.3'
    }
    $null = New-Item -ItemType Directory -Path $dir
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    & icacls $dir /inheritance:r /grant:r "*$($sid):(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    $null = New-Item -ItemType Directory -Path (Join-Path $dir 'dynamicconfig'),(Join-Path $dir 'state')
    foreach ($name in @('app-password','temporal-password')) { Set-Content -LiteralPath (Join-Path $dir $name) -Value (New-Secret) -Encoding utf8 -NoNewline }
    Copy-Item (Join-Path $root 'temporal/hardened/provision.sql') (Join-Path $dir 'provision.sql')
    Copy-Item (Join-Path $root 'temporal/dynamicconfig/development-sql.yaml') (Join-Path $dir 'dynamicconfig/development-sql.yaml')
    @{identities=@(@{name='local_operator';credentials=@(@{accessKey=(New-Secret);secretKey=(New-Secret)});actions=@('Admin','Read','Write','List','Tagging')})} | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $dir 's3.json') -Encoding utf8
    $seaweed='chrislusf/seaweedfs:latest@sha256:7ca46aeae2f223b37e5d91593c17ab37738eec6df6ab69b48a0487f7643342b9'
    $mailpit='axllent/mailpit:latest@sha256:23a2ef85bc50853ab3093645d1d64679afd8887e89da5e48a88940c172591a4e'
    if ($selected -and $selected.TEMPORAL_SERVER_IMAGE) {
        $seaweed=$selected.SEAWEFS_IMAGE
        $mailpit=$selected.MAILPIT_IMAGE
        Set-Content -LiteralPath (Join-Path $dir 'temporal-current.env') -Value @("TEMPORAL_SERVER_IMAGE=$($selected.TEMPORAL_SERVER_IMAGE)","NGINX_IMAGE=$($selected.NGINX_IMAGE)") -Encoding utf8
    }
    if ($selected.PGADMIN_IMAGE) {
        Assert-DesktopRuntimeImage $selected.TRAEFIK_IMAGE 'TRAEFIK_IMAGE'
        Set-Content -LiteralPath (Join-Path $dir 'object-security.env') -Value "S3_RELAY_IMAGE=$($selected.TRAEFIK_IMAGE)" -Encoding utf8
    }
    $temporalDatabaseImage=if ($PreparedDatabaseImages.postgresBase) {'nuxt-layers/postgres-base:local'} else {'postgres:18-bookworm@sha256:e742a2668255221388004f3a42b6150a2103f5054ab3a4a93ae9e4f01e551c35'}
    @("TEMPORAL_POSTGRES_IMAGE=$temporalDatabaseImage","LOCAL_CONFIG_DIR='$($dir.Replace('\','/'))'","SEAWEFS_IMAGE=$seaweed","MAILPIT_IMAGE=$mailpit","H1_MIGRATION=$(New-Secret)","H1_EXECUTION=$(New-Secret)","H1_VISIBILITY=$(New-Secret)") | Set-Content -LiteralPath (Join-Path $dir 'development.env') -Encoding utf8
}
foreach ($name in @('app-password','temporal-password','provision.sql','s3.json','development.env','dynamicconfig/development-sql.yaml','state')) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir $name))) { throw 'Incomplete protected configuration; reconcile without regenerating credentials.' }
}
. (Join-Path $PSScriptRoot 'desktop-backup-repositories.ps1')
Assert-NoLegacyDesktopProfile $dir
$compose = @('compose','--project-name',$project,'--env-file',(Join-Path $dir 'development.env'),'-f',(Join-Path $root 'hosting/compose.local.yaml'))
. (Join-Path $PSScriptRoot 'desktop-object-security.ps1')
$objectOverlay=@(Get-DesktopObjectSecurityOverlay $dir $root)
if ($selected.PGADMIN_IMAGE -and (-not $objectOverlay.Count -or (Get-Content -LiteralPath (Join-Path $dir 'object-security.env') -Raw).Trim() -cne "S3_RELAY_IMAGE=$($selected.TRAEFIK_IMAGE)")) { throw 'Object network profile differs from approved installation; explicit migration required.' }
$compose += $objectOverlay
$backrestEnabled = Test-Path (Join-Path $dir 'backrest/enabled')
if (-not $backrestEnabled) {
    foreach ($id in @(docker ps -aq --filter "label=com.docker.compose.project=$project")) {
        if ((docker inspect --format '{{range .Mounts}}{{if eq .Destination "/backup"}}backup{{end}}{{end}}' $id) -eq 'backup') { throw 'Existing backup mount without enabled profile; reconcile before startup.' }
    }
}
if ($backrestEnabled) {
    foreach ($name in @('app-password','temporal-password','package-version')) {
        if (-not (Test-Path -LiteralPath (Join-Path $dir "backrest/$name") -PathType Leaf)) { throw 'Incomplete database backup configuration.' }
    }
    $compose += @(Get-DesktopBackupOverlay $dir $root)
}
if (-not $ImageLock -and (Test-Path (Join-Path $dir 'temporal-security')) -and -not (Test-Path (Join-Path $dir 'temporal-security/enabled'))) { throw 'Incomplete Temporal security configuration; reconcile before startup.' }
. (Join-Path $PSScriptRoot 'desktop-temporal-profile.ps1')
$current=Get-DesktopTemporalProfile $dir
if ($selected -and [bool]$selected.TEMPORAL_SERVER_IMAGE -ne [bool]$current) { throw 'Temporal profile differs from existing installation; explicit migration required.' }
if ($current -and $selected) {
    if ($current.image -ne $selected.TEMPORAL_SERVER_IMAGE -or $current.nginx -ne $selected.NGINX_IMAGE) { throw 'Installed server image differs from reviewed lock.' }
    foreach ($key in @('SEAWEFS_IMAGE','MAILPIT_IMAGE')) {
        if ("$key=$($selected[$key])" -cnotin @(Get-Content -LiteralPath (Join-Path $dir 'development.env'))) { throw 'Provider image differs from installed profile.' }
    }
}
if ($ImageLock) { & (Join-Path $PSScriptRoot 'initialise-desktop-temporal-security.ps1') -ImageLock $ImageLock }
$secureTemporal = Test-Path (Join-Path $dir 'temporal-security/enabled')
if ($secureTemporal) {
    if (Test-Path (Join-Path $dir 'temporal-security/rotation-pending.json')) { throw 'Temporal rotation is incomplete; reconcile before startup.' }
    . (Join-Path $PSScriptRoot '../desktop/temporal/credentials.ps1')
    foreach ($file in @('server/internode.crt','server/frontend.crt','operator/client.crt')) { Assert-DesktopTemporalCertificate (Join-Path $dir "temporal-security/$file") }
    $compose += @('-f',(Join-Path $root 'desktop/compose.temporal-security.yaml'))
}
$compose+=@(Get-DesktopCurrentTemporalOverlay $dir $root)
# Validate rendered bindings without displaying interpolated credentials.
$rendered = (Invoke-Docker @compose config --format json | Out-String) | ConvertFrom-Json -AsHashtable
$expected = @{ 'postgres-app'=@(5432); 'postgres-temporal'=@(); temporal=@(7233); seaweedfs=@(8333); mailpit=@(1025,8025) }
if ($objectOverlay.Count) {
    $expected.seaweedfs=@()
    $expected['seaweed-s3']=@(8333)
    $expected.mailpit=@()
    $expected['mailpit-smtp']=@(1025)
    if (-not $rendered.networks.'mail-private'.internal -or @($rendered.services.mailpit.networks.Keys).Count -ne 1 -or -not $rendered.services.mailpit.networks.Contains('mail-private')) { throw 'Private mail inspection network required.' }
    if (-not $rendered.networks.'object-private'.internal -or @($rendered.services.seaweedfs.networks.Keys).Count -ne 1 -or -not $rendered.services.seaweedfs.networks.Contains('object-private')) { throw 'Private object network required.' }
}
if ($secureTemporal) { $expected.jwks = @(); if (-not $rendered.networks.security.internal -or $rendered.services.temporal.environment.TEMPORAL_TLS_REQUIRE_CLIENT_AUTH -ne 'true') { throw 'Authenticated Temporal policy missing.' } }
if (Compare-Object @($expected.Keys | Sort-Object) @($rendered.services.Keys | Sort-Object)) { throw 'Unexpected service set.' }
if (-not $rendered.networks.persistence.internal) { throw 'Temporal persistence network must be internal.' }
$runtime=Get-Content -Raw -LiteralPath (Join-Path $root 'hosting/application-runtime.json') | ConvertFrom-Json -AsHashtable
$expectedCommand=@($runtime.command)
if ($backrestEnabled) { $expectedCommand+=@($runtime.archiveCommand) }
$appService=$rendered.services[$runtime.service]
if (($appService.command | ConvertTo-Json -Compress) -ne ($expectedCommand | ConvertTo-Json -Compress) -or $appService.restart -ne $runtime.restart) { throw 'Application database runtime differs from shared policy.' }
Remove-Variable appService
foreach ($name in $expected.Keys) {
    $service = $rendered.services[$name]
    if ($service.privileged -or $service.network_mode -eq 'host' -or $service.devices -or $service.restart -ne 'unless-stopped') { throw "Unsafe service configuration: $name" }
    $ports = @($service.ports | Where-Object { $_ })
    foreach ($p in $ports) {
        if ($p.host_ip -ne '127.0.0.1' -or $p.protocol -ne 'tcp' -or "$($p.target)" -ne "$($p.published)") { throw "Unsafe binding: $name" }
    }
    if ($ports.Count -ne $expected[$name].Count -or ($ports.Count -and (Compare-Object @($ports.target | Sort-Object) @($expected[$name] | Sort-Object)))) { throw "Unexpected ports: $name" }
    if ($backrestEnabled -and $name -in @('postgres-app','postgres-temporal')) {
        $mount = @($service.volumes | Where-Object target -eq '/backup')
        $repositories = Get-DesktopBackupRepositories $dir
        $kind = if ($name -eq 'postgres-app') { 'app' } else { 'temporal' }
        if ($mount.Count -ne 1 -or $mount[0].read_only -or ($repositories -and ($mount[0].type -ne 'bind' -or -not (Test-Path -LiteralPath $mount[0].source -PathType Container) -or [IO.Path]::GetFullPath($mount[0].source) -ne [IO.Path]::GetFullPath($repositories[$kind]))) -or (-not $repositories -and $mount[0].type -ne 'volume') -or $service.command -notcontains 'archive_mode=on') { throw "Invalid backup mount or archive policy: $name" }
        $tag = if ($name -eq 'postgres-app') { 'nuxt-layers/desktop-app-backrest:local' } else { 'nuxt-layers/desktop-temporal-backrest:local' }
        if ($service.image -ne $tag -or -not @(docker image ls --filter "reference=$tag" --format '{{.ID}}').Count) { throw "Backup-enabled database image missing: $name" }
    } elseif ($name -eq 'postgres-temporal' -and $service.image -eq 'nuxt-layers/postgres-base:local') {
        if (-not $PreparedDatabaseImages -or (docker image inspect $service.image --format '{{.Id}}').Trim() -ne $PreparedDatabaseImages.postgresBase) { throw 'Prepared Temporal database base identity differs.' }
    } elseif ($current -and $name -in @('temporal','jwks')) {
        $role=if ($name -eq 'temporal') {'TEMPORAL_SERVER_IMAGE'} else {'NGINX_IMAGE'}
        $ref=if ($name -eq 'temporal') {$current.image} else {$current.nginx}
        if ($service.image -cne $ref) { throw 'Current provider reference differs from installed profile.' }
        Assert-DesktopRuntimeImage $ref $role
    } elseif ($name -ne 'postgres-app' -and $service.image -notmatch '@sha256:[a-f0-9]{64}$') { throw "Unpinned image: $name" }
}
Remove-Variable rendered
# Do not silently replace existing image or data; explicit rebuild is separate.
$imageIds = @(docker image ls --filter 'reference=nuxt-layers/postgres-extended:pg18-dev' --format '{{.ID}}')
if (-not $imageIds.Count) {
    if ($PreparedDatabaseImages) { throw 'Prepared application image is missing; no installation-time rebuild permitted.' }
    Invoke-Docker build -t nuxt-layers/postgres-extended:pg18-dev (Join-Path $root 'postgres')
}
& (Join-Path $PSScriptRoot 'verify-development.ps1') -PolicyOnly
if ((Test-Path (Join-Path $dir 'state/temporal-ready')) -and 'nuxt-layers-development_temporal_data' -notin $existingVolumes) { throw 'Temporal marker exists without its data volume; reconcile before startup.' }
Invoke-Docker @compose up -d --pull never --no-build --wait postgres-app postgres-temporal
if ($secureTemporal) { Invoke-Docker @compose up -d --pull never --no-build --wait jwks }
. (Join-Path $PSScriptRoot 'desktop-object-guard.ps1')
$shared=Enter-DesktopObjectGuard $dir
try {
    if (Test-Path -LiteralPath (Join-Path $dir 'object-backup-restart-pending.json')) { throw 'Reconcile previous manual object restart intent first.' }
    $objectServices=@('seaweedfs','mailpit')
    if ($objectOverlay.Count) { $objectServices+=@('seaweed-s3','mailpit-smtp') }
    if (-not $current) { $objectServices+='temporal' }
    Invoke-Docker @compose up -d --pull never --no-build @objectServices
} finally { Exit-DesktopObjectGuard $shared }
& (Join-Path $PSScriptRoot 'initialise-development-temporal.ps1') -ConfigDirectory $dir -Authenticated:$secureTemporal
if ($current) { Invoke-Docker @compose up -d --pull never --no-build temporal }
if ($secureTemporal) { & (Join-Path $PSScriptRoot 'invoke-desktop-temporal-admin.ps1') -Namespace default -Operation Ensure }
& (Join-Path $PSScriptRoot 'verify-development.ps1')
Invoke-Docker @compose ps
Write-Host 'Development containers started. Verify frontend and consumer readiness; no production acceptance claimed.'
