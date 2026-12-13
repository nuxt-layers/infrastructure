#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,[switch]$AcceptIngressTrustChange)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
foreach ($name in @('DOCKER_HOST','DOCKER_CONTEXT','COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_PROJECT_NAME','DESKTOP_SUPPORT_DIR','TRAEFIK_IMAGE','COREDNS_IMAGE','NGINX_IMAGE','PGADMIN_IMAGE','VALKEY_ADMIN_IMAGE','TEMPORAL_UI_IMAGE','SEAWEFS_IMAGE','COMPOSE_ENV_FILES')) {
    if (Test-Path "Env:$name") { throw "Unset $name before provisioning." }
}
if ((docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\support'
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
foreach ($name in @('TRAEFIK_IMAGE','COREDNS_IMAGE')) {
    Assert-DesktopRuntimeImage $lock[$name] $name
}
if ($lock.NGINX_IMAGE) { Assert-DesktopRuntimeImage $lock.NGINX_IMAGE 'NGINX_IMAGE' 'nginx:1.30.9-alpine' }
if (-not (Test-Path $dir)) {
    $null = New-Item -ItemType Directory -Path $dir
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    icacls $dir /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    $null = New-Item -ItemType Directory -Path (Join-Path $dir 'routes'),(Join-Path $dir 'dns'),(Join-Path $dir 'certificates')
}
foreach ($name in @('routes','dns','certificates')) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir $name) -PathType Container)) { throw 'Incomplete support configuration; reconcile first.' }
}
$lines=@("DESKTOP_SUPPORT_DIR='$($dir.Replace('\','/'))'","TRAEFIK_IMAGE=$($lock.TRAEFIK_IMAGE)","COREDNS_IMAGE=$($lock.COREDNS_IMAGE)","NGINX_IMAGE=$($lock.NGINX_IMAGE)")
$admin=[bool]$lock.PGADMIN_IMAGE -and [bool]$lock.VALKEY_ADMIN_IMAGE -and [bool]$lock.TEMPORAL_UI_IMAGE
if (-not $admin -and ($lock.PGADMIN_IMAGE -or $lock.VALKEY_ADMIN_IMAGE -or $lock.TEMPORAL_UI_IMAGE)) { throw 'Incomplete administration image selection.' }
if ($admin) {
    if (-not (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'NuxtLayers/development/object-security.env'))) { throw 'Private object profile required before browser administration.' }
    $security=Join-Path $env:LOCALAPPDATA 'NuxtLayers/development/temporal-security'
    foreach ($file in @('ui-client/ca.crt','ui-client/client.crt','ui-client/client.key','ui-gateway/route.yaml')) {
        if (-not (Test-Path -LiteralPath (Join-Path $security $file) -PathType Leaf)) { throw 'Temporal UI credentials must be provisioned before support startup.' }
    }
    & (Join-Path $PSScriptRoot 'prepare-desktop-administration.ps1') -SupportDirectory $dir -ImageLock $lock
    $lines+=@("PGADMIN_IMAGE=$($lock.PGADMIN_IMAGE)","VALKEY_ADMIN_IMAGE=$($lock.VALKEY_ADMIN_IMAGE)","TEMPORAL_UI_IMAGE=$($lock.TEMPORAL_UI_IMAGE)","SEAWEFS_IMAGE=$($lock.SEAWEFS_IMAGE)")
} elseif (Test-Path -LiteralPath (Join-Path $dir 'administration')) { throw 'Existing administration profile requires its installed image lock.' }
& (Join-Path $PSScriptRoot 'configure-desktop-ingress.ps1') -Operation Ensure -AcceptIngressTrustChange:$AcceptIngressTrustChange | Out-Null
$lines | Set-Content -LiteralPath (Join-Path $dir 'support.env') -Encoding utf8
$compose = @('compose','--project-name','nuxt-layers-support','--env-file',(Join-Path $dir 'support.env'),'-f',(Join-Path $root 'desktop/compose.support.yaml'))
if ($admin) { $compose+=@('-f',(Join-Path $root 'desktop/compose.administration.yaml')) }
$config = (docker @compose config --format json | Out-String) | ConvertFrom-Json -AsHashtable
$expected = @{proxy=@('443:8443/tcp');dns=@('15353:53/udp','15353:53/tcp');site=@()}
if ($admin) {
    foreach ($name in @('pgadmin','valkey-admin','application-relay','temporal-relay','control-relay','seaweed-admin','temporal-ui','temporal-ui-gateway','temporal-frontend-relay')) { $expected[$name]=@() }
    if (-not $config.networks.administration.internal -or $config.services.pgadmin.image -cne $lock.PGADMIN_IMAGE -or $config.services['valkey-admin'].image -cne $lock.VALKEY_ADMIN_IMAGE) { throw 'Unsafe administration network or image selection.' }
    if ($config.services.'temporal-ui'.image -cne $lock.TEMPORAL_UI_IMAGE -or -not $config.networks.'temporal-ui-private'.internal -or @($config.services.'temporal-ui'.networks.Keys).Count -ne 1 -or -not $config.services.'temporal-ui'.networks.Contains('temporal-ui-private')) { throw 'Unsafe Temporal UI boundary.' }
    foreach ($name in @('pgadmin','valkey-admin')) {
        if (@($config.services[$name].networks.Keys).Count -ne 1 -or -not $config.services[$name].networks.Contains('administration')) { throw 'Administration UI must have only its private network.' }
    }
}
if (Compare-Object @($expected.Keys | Sort-Object) @($config.services.Keys | Sort-Object)) { throw 'Unexpected supporting services.' }
foreach ($name in $expected.Keys) {
    $s = $config.services[$name]
    if ($s.privileged -or $s.network_mode -eq 'host' -or $s.devices -or $s.restart -ne 'unless-stopped') { throw "Unsafe service: $name" }
    $actual = @($s.ports | Where-Object { $_ } | ForEach-Object {
        if ($_.host_ip -ne '127.0.0.1') { throw 'Unsafe ingress binding.' }
        "$($_.published):$($_.target)/$($_.protocol)"
    })
    if ($actual.Count -ne $expected[$name].Count -or ($actual.Count -and (Compare-Object $actual $expected[$name]))) { throw "Unexpected ports: $name" }
}
Remove-Variable config
docker @compose up -d --pull never --no-build --wait --wait-timeout 120
Write-Host 'Local ingress started; certificate and DNS protocol acceptance remains required.'
