#Requires -Version 7
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$expected = @{
 'nuxt-layers-development'=@('postgres-app','postgres-temporal','temporal','seaweedfs','mailpit')
 'nuxt-layers-management'=@('coolify','postgres','redis','management-host')
 'nuxt-layers-support'=@('proxy','dns','site')
}
if (Test-Path (Join-Path $env:LOCALAPPDATA 'NuxtLayers/development/temporal-security/enabled')) { $expected['nuxt-layers-development'] += 'jwks' }
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
if (Test-Path -LiteralPath (Join-Path $base 'development/object-security.env')) { $expected['nuxt-layers-development']+=@('seaweed-s3','mailpit-smtp') }
if (Test-Path -LiteralPath (Join-Path $base 'support/administration/profile.json')) { $expected['nuxt-layers-support']+=@('pgadmin','valkey-admin','application-relay','temporal-relay','control-relay','seaweed-admin','temporal-ui','temporal-ui-gateway','temporal-frontend-relay') }
if (Test-Path (Join-Path $base 'operations/maintenance.json')) {
    $config=Get-Content -LiteralPath (Join-Path $base 'operations/maintenance.json') -Raw | ConvertFrom-Json
    $expected['nuxt-layers-maintenance']=@('temporal-token-renewal','ingress-renewal')
    if ($config.fileBackup) { $expected['nuxt-layers-maintenance'] += 'file-backup' }
}
$result = foreach ($project in $expected.Keys) {
    foreach ($service in $expected[$project]) {
        $ids = @(docker ps -aq --filter "label=com.docker.compose.project=$project" --filter "label=com.docker.compose.service=$service")
        $state = 'unknown'
        if ($ids.Count -eq 1) {
            $s = (docker inspect --format '{{json .State}}' $ids[0]) | ConvertFrom-Json
            $state = if (-not $s.Running) { 'unavailable' } elseif ($s.Health.Status -eq 'healthy') { 'container-healthy' } elseif ($s.Health.Status -eq 'unhealthy') { 'degraded' } else { 'running-unverified' }
        } elseif ($ids.Count -eq 0) { $state = 'missing' }
        [pscustomobject]@{ project=$project; service=$service; state=$state; observedAt=[datetime]::UtcNow.ToString('o') }
    }
}
$result | ConvertTo-Json -Depth 3
