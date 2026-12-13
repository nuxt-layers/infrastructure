#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,[switch]$AcceptIngressTrustChange)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
foreach ($name in @('DOCKER_HOST','DOCKER_CONTEXT','COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_PROJECT_NAME','DESKTOP_SUPPORT_DIR','TRAEFIK_IMAGE','COREDNS_IMAGE','NGINX_IMAGE')) {
    if (Test-Path "Env:$name") { throw "Unset $name before provisioning." }
}
if ((docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\support'
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
foreach ($name in @('TRAEFIK_IMAGE','COREDNS_IMAGE')) {
    if ($lock[$name] -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') { throw "Reviewed immutable image required: $name" }
}
if ($lock.NGINX_IMAGE -and $lock.NGINX_IMAGE -notmatch '^nginx:1\.30\.9-alpine@sha256:[a-f0-9]{64}$') { throw 'Reviewed support image required.' }
if (-not (Test-Path $dir)) {
    $null = New-Item -ItemType Directory -Path $dir
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    icacls $dir /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    $null = New-Item -ItemType Directory -Path (Join-Path $dir 'routes'),(Join-Path $dir 'dns'),(Join-Path $dir 'certificates')
}
foreach ($name in @('routes','dns','certificates')) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir $name) -PathType Container)) { throw 'Incomplete support configuration; reconcile first.' }
}
& (Join-Path $PSScriptRoot 'configure-desktop-ingress.ps1') -Operation Ensure -AcceptIngressTrustChange:$AcceptIngressTrustChange | Out-Null
@("DESKTOP_SUPPORT_DIR='$($dir.Replace('\','/'))'","TRAEFIK_IMAGE=$($lock.TRAEFIK_IMAGE)","COREDNS_IMAGE=$($lock.COREDNS_IMAGE)","NGINX_IMAGE=$($lock.NGINX_IMAGE)") | Set-Content -LiteralPath (Join-Path $dir 'support.env') -Encoding utf8
$compose = @('compose','--project-name','nuxt-layers-support','--env-file',(Join-Path $dir 'support.env'),'-f',(Join-Path $root 'desktop/compose.support.yaml'))
$config = (docker @compose config --format json | Out-String) | ConvertFrom-Json -AsHashtable
$expected = @{proxy=@('443:8443/tcp');dns=@('15353:53/udp','15353:53/tcp');site=@()}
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
docker @compose up -d --wait --wait-timeout 120
Write-Host 'Local ingress started; certificate and DNS protocol acceptance remains required.'
