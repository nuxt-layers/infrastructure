#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][securestring]$ApiToken,[switch]$AcceptManagementAuthority,[string]$ImageLock)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if (-not $AcceptManagementAuthority) { throw 'Explicit management authority required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\management'
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
if (-not $ImageLock) {
    $configPath=Join-Path $env:LOCALAPPDATA 'NuxtLayers/operations/maintenance.json'
    if (-not (Test-Path -LiteralPath $configPath)) { throw 'Supply the reviewed installed runtime image lock.' }
    $ImageLock=(Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json).imageLock
}
$lock=Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
Assert-DesktopRuntimeImage $lock.NGINX_IMAGE 'NGINX_IMAGE'
$probeId=(docker image inspect --format '{{.Id}}' $lock.NGINX_IMAGE | Out-String).Trim()
$guard = [IO.File]::Open((Join-Path $dir 'registration.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $statePath = Join-Path $dir 'registration.json'
    $state = Get-Content -LiteralPath $statePath -Raw | ConvertFrom-Json -AsHashtable
    if ($state.serverUuid -notmatch '^[a-zA-Z0-9-]+$') { throw 'Registered Desktop server required.' }
    function Api([string]$Method,[string]$Path,$Body) {
        $p = @{Method=$Method;Uri="http://127.0.0.1:8000/api/v1/$Path";Authentication='Bearer';Token=$ApiToken;AllowUnencryptedAuthentication=$true;MaximumRedirection=0;NoProxy=$true;TimeoutSec=30;ErrorAction='Stop'}
        if ($null -ne $Body) { $p.ContentType='application/json';$p.Body=($Body | ConvertTo-Json -Depth 8 -Compress) }
        try { Invoke-RestMethod @p } catch { throw "Coolify API operation failed: $Method $Path. Reconcile without duplicate creation." }
    }
    function Save { $state | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath "$statePath.next" -Encoding utf8; [IO.File]::Move("$statePath.next",$statePath,$true) }
    $proxy = Api GET "servers/$($state.serverUuid)/proxy" $null
    $proxyType = $proxy.proxy_type
    if ("$proxyType".ToLowerInvariant() -ne 'none') { throw 'Coolify proxy is not confirmed disabled.' }
    $validated=$false
    for ($i=0;$i -lt 60;$i++) {
        $server=Api GET "servers/$($state.serverUuid)" $null
        if ($server.settings.is_reachable -and $server.settings.is_usable) { $validated=$true;break }
        Start-Sleep -Seconds 3
    }
    if (-not $validated) { throw 'Coolify server validation did not establish a usable management host.' }
    $name = 'nuxt-layers-desktop-probe'
    if (-not $state.projectUuid) {
        if (@((Api GET 'projects' $null) | Where-Object name -eq $name).Count) { throw 'Existing project requires reconciliation.' }
        $project = Api POST 'projects' @{name=$name;description='Local synthetic deployment only'}
        if ($project.uuid -notmatch '^[a-zA-Z0-9-]+$') { throw 'Unexpected project response.' }
        $state.projectUuid=$project.uuid;Save
    }
    $environments = @(Api GET "projects/$($state.projectUuid)/environments" $null)
    $environment = @($environments | Where-Object name -eq 'production')
    if ($environment.Count -ne 1) { throw 'Expected one default environment.' }
    $destinations = @(Api GET "servers/$($state.serverUuid)/destinations" $null)
    if ($destinations.Count -ne 1 -or $destinations[0].uuid -notmatch '^[a-zA-Z0-9-]+$') { throw 'Expected one Desktop destination.' }
    $compose = @'
services:
  bind-probe:
    image: __REVIEWED_IMAGE__
    pull_policy: never
    restart: unless-stopped
    volumes:
      - /var/lib/docker/volumes/nuxt-layers-management_daemon_data/_data/nuxt-layers-probe:/usr/share/nginx/html:ro
    ports:
      - "127.0.0.1:18082:80"
    healthcheck:
      test: ["CMD-SHELL","wget -qO- http://127.0.0.1/ | grep -qx nuxt-layers-desktop-bind-probe-v1"]
      interval: 5s
      timeout: 3s
      retries: 10
    labels:
      nuxt-layers.scope: desktop-coolify-probe
'@
    $compose=$compose.Replace('__REVIEWED_IMAGE__',$lock.NGINX_IMAGE)
    $sha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($compose)))
    if (-not $state.probeUuid) {
        if (@((Api GET 'services' $null) | Where-Object name -eq $name).Count) { throw 'Existing service requires reconciliation.' }
        $service = Api POST 'services' @{name=$name;project_uuid=$state.projectUuid;environment_name='production';server_uuid=$state.serverUuid;destination_uuid=$destinations[0].uuid;docker_compose_raw=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($compose));instant_deploy=$false}
        if ($service.uuid -notmatch '^[a-zA-Z0-9-]+$') { throw 'Unexpected service response.' }
        $state.probeUuid=$service.uuid;$state.probeSha=$sha;Save
    }
    if ($state.probeSha -ne $sha) { throw 'Probe definition changed; reconcile explicitly.' }
    $current=Api GET "services/$($state.probeUuid)" $null
    if ($current.uuid -ne $state.probeUuid -or $current.name -ne $name) { throw 'Recorded probe identity differs.' }
    $null = Api POST "services/$($state.probeUuid)/start" $null
    $ready=$false
    for ($i=0;$i -lt 60;$i++) {
        try {
            $body = Invoke-RestMethod -Uri 'http://127.0.0.1:18082/' -NoProxy -MaximumRedirection 0 -TimeoutSec 3
            if ("$body".Trim() -ceq 'nuxt-layers-desktop-bind-probe-v1') { $ready=$true;break }
        } catch {}
        Start-Sleep -Seconds 3
    }
    if (-not $ready) { throw 'Coolify deployment did not produce the expected local content.' }
    $ids = @(docker ps -q --filter 'label=nuxt-layers.scope=desktop-coolify-probe')
    if ($ids.Count -ne 1) { throw 'Probe container identity not unique.' }
    $inspect = @(docker inspect $ids[0] | Out-String | ConvertFrom-Json)[0]
    if ($inspect.Image -cne $probeId) { throw 'Probe executed an image other than the reviewed runtime.' }
    $binding = @($inspect.HostConfig.PortBindings.'80/tcp')
    $mount = @($inspect.Mounts | Where-Object Destination -eq '/usr/share/nginx/html')
    if ($binding.Count -ne 1 -or $binding[0].HostIp -ne '127.0.0.1' -or $binding[0].HostPort -ne '18082' -or $mount.Count -ne 1 -or $mount[0].RW -or $mount[0].Source -ne '/var/lib/docker/volumes/nuxt-layers-management_daemon_data/_data/nuxt-layers-probe' -or $inspect.HostConfig.Privileged -or $inspect.HostConfig.NetworkMode -eq 'host') { throw 'Applied probe configuration differs from approved local policy.' }
    $state.probeVerifiedAt=[datetime]::UtcNow.ToString('o');Save
    Write-Host 'Coolify deployed the synthetic loopback resource and the shared daemon path was read by the deployed container.'
} finally { $guard.Dispose() }
