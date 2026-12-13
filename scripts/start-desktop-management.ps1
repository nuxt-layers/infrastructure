#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,[switch]$AcceptManagementAuthority,[switch]$AcceptManagementStorageMigration,[System.Collections.IDictionary]$PreparedImages)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
if (-not $AcceptManagementAuthority) { throw 'Coolify management has Docker daemon authority; explicit acceptance required.' }
foreach ($name in @('DOCKER_HOST','DOCKER_CONTEXT','COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_PROJECT_NAME','DESKTOP_CONFIG_DIR','COOLIFY_IMAGE','COOLIFY_POSTGRES_IMAGE','COOLIFY_REDIS_IMAGE','DOCKER_CLI_IMAGE','MANAGEMENT_BASE_IMAGE','NODE_BUILD_IMAGE','COOLIFY_DB_PASSWORD','COOLIFY_REDIS_PASSWORD')) {
    if (Test-Path "Env:$name") { throw "Unset $name before provisioning." }
}
if ((docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$project = 'nuxt-layers-management'
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\management'
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
$names = @('COOLIFY_IMAGE','COOLIFY_POSTGRES_IMAGE','COOLIFY_REDIS_IMAGE','DOCKER_CLI_IMAGE')
if ($lock.MANAGEMENT_BASE_IMAGE -or $PreparedImages) { $names += 'MANAGEMENT_BASE_IMAGE' }
if ($lock.NODE_BUILD_IMAGE -or $PreparedImages) { $names += 'NODE_BUILD_IMAGE' }
foreach ($name in $names) {
    Assert-DesktopRuntimeImage $lock[$name] $name
}
function New-Secret { [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant() }
$volumes = @(docker volume ls --filter "label=com.docker.compose.project=$project" --format '{{.Name}}')
if (-not (Test-Path $dir)) {
    if ($volumes.Count) { throw 'Management volumes exist without configuration; recover first.' }
    $null = New-Item -ItemType Directory -Path $dir
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    icacls $dir /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    $db = New-Secret
    $redis = New-Secret
    $key = [Convert]::ToBase64String([Security.Cryptography.RandomNumberGenerator]::GetBytes(32))
    @("APP_KEY=base64:$key",'APP_ENV=production','APP_DEBUG=false','APP_URL=http://127.0.0.1:8000','DB_HOST=postgres','DB_PORT=5432','DB_DATABASE=coolify','DB_USERNAME=coolify',"DB_PASSWORD=$db",'REDIS_HOST=redis',"REDIS_PASSWORD=$redis","PUSHER_APP_ID=$(New-Secret)","PUSHER_APP_KEY=$(New-Secret)","PUSHER_APP_SECRET=$(New-Secret)") | Set-Content -LiteralPath (Join-Path $dir 'coolify.env') -Encoding utf8
    $lines = @("DESKTOP_CONFIG_DIR='$($dir.Replace('\','/'))'","COOLIFY_DB_PASSWORD=$db","COOLIFY_REDIS_PASSWORD=$redis")
    foreach ($name in $names) { $lines += "$name=$($lock[$name])" }
    $lines | Set-Content -LiteralPath (Join-Path $dir 'management.env') -Encoding utf8
    # Generate the SSH key using the reviewed Linux CLI environment, not PowerShell native empty-argument handling.
    docker run --rm --network none --entrypoint sh -v "${dir}:/keys" $lock.DOCKER_CLI_IMAGE -ec 'umask 077; ssh-keygen -q -t ed25519 -N "" -f /keys/management'
}
foreach ($file in @('coolify.env','management.env','management','management.pub')) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir $file) -PathType Leaf)) { throw 'Incomplete management configuration; reconcile without regenerating secrets.' }
}
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
foreach ($path in @('development/object-control','operations','operations/monitor')) {
    $null=New-Item -ItemType Directory -Force -Path (Join-Path $base $path)
}
$sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
icacls (Join-Path $base 'operations') /inheritance:r /grant:r "*$($sid):(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
$compose = @('compose','--project-name',$project,'--env-file',(Join-Path $dir 'management.env'),'-f',(Join-Path $root 'desktop/compose.management.yaml'))
$config = (docker @compose config --format json | Out-String) | ConvertFrom-Json -AsHashtable
if (-not $config.networks.control.internal) { throw 'Control persistence must be isolated.' }
$expected = @{coolify=@('8000:8080','6001:6001','6002:6002');postgres=@();redis=@();'management-host'=@()}
if (Compare-Object @($expected.Keys | Sort-Object) @($config.services.Keys | Sort-Object)) { throw 'Unexpected management services.' }
foreach ($name in $expected.Keys) {
    $s = $config.services[$name]
    if ($s.privileged -or $s.network_mode -eq 'host' -or $s.devices -or $s.restart -ne 'unless-stopped') { throw "Unsafe management service: $name" }
    $actual = @($s.ports | Where-Object { $_ } | ForEach-Object {
        if ($_.host_ip -ne '127.0.0.1' -or $_.protocol -ne 'tcp') { throw 'Unsafe management binding.' }
        "$($_.published):$($_.target)"
    })
    if ($actual.Count -ne $expected[$name].Count -or ($actual.Count -and (Compare-Object $actual $expected[$name]))) { throw "Unexpected ports: $name" }
    if ($name -eq 'coolify') {
        if ($s.image -ne 'nuxt-layers/desktop-coolify:local' -or $s.build.args.COOLIFY_BASE -ne $lock.COOLIFY_IMAGE -or ($lock.NODE_BUILD_IMAGE -and $s.build.args.NODE_IMAGE -ne $lock.NODE_BUILD_IMAGE) -or $s.environment.NUXT_LAYERS_DESKTOP_SHARED_DAEMON -ne '1' -or $s.environment.APP_ENV -ne 'production') { throw 'Coolify derivative does not match reviewed base or local translation policy.' }
    } elseif ($name -eq 'management-host') {
        if ($s.build.args.CLI_IMAGE -ne $lock.DOCKER_CLI_IMAGE -or ($lock.MANAGEMENT_BASE_IMAGE -and $s.build.args.MANAGEMENT_BASE -ne $lock.MANAGEMENT_BASE_IMAGE)) { throw 'Management base or CLI differs from the reviewed lock.' }
    } elseif ($s.image -ne $lock[@{postgres='COOLIFY_POSTGRES_IMAGE';redis='COOLIFY_REDIS_IMAGE'}[$name]]) { throw 'Image lock differs from persisted configuration; explicit upgrade required.' }
}
Remove-Variable config
# Build the reviewed derivative before stopping legacy services.
if ($PreparedImages) {
    foreach ($name in @('coolify','management')) {
        $tag=if ($name -eq 'coolify') {'nuxt-layers/desktop-coolify:local'}else{'nuxt-layers/desktop-management:local'}
        if ($PreparedImages[$name] -notmatch '^sha256:[a-f0-9]{64}$' -or (docker image inspect $tag --format '{{.Id}}').Trim() -ne $PreparedImages[$name]) { throw 'Prepared management image mismatch.' }
    }
} else {
    foreach ($tag in @('nuxt-layers/desktop-coolify:local','nuxt-layers/desktop-management:local')) { docker image inspect $tag --format '{{.Id}}' | Out-Null }
}
& (Join-Path $PSScriptRoot 'prepare-desktop-management-data.ps1') -ImageLock $ImageLock -AcceptManagementAuthority -AcceptManagementStorageMigration:$AcceptManagementStorageMigration
docker @compose up -d --no-build --pull never --wait --wait-timeout 300
# Only the public host identity is read back; never print private credentials.
docker @compose exec -T management-host ssh-keygen -l -f /host-keys/ssh_host_ed25519_key.pub
Write-Host 'Management containers started. Coolify onboarding and SSH registration require operator verification.'
