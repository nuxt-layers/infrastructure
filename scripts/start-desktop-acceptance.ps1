#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,[switch]$Stop)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
foreach ($name in @('COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_PROJECT_NAME','WIREMOCK_IMAGE','TOXIPROXY_IMAGE')) { if (Test-Path "Env:$name") { throw "Unset $name first." } }
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
try {
    foreach ($name in @('WIREMOCK_IMAGE','TOXIPROXY_IMAGE')) {
        if ($lock[$name] -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') { throw "Reviewed digest required: $name" }
        Set-Item "Env:$name" $lock[$name]
    }
    $compose = @('compose','--project-name','nuxt-layers-acceptance','-f',(Join-Path $root 'desktop/compose.acceptance.yaml'),'--profile','acceptance')
    if ($Stop) { docker @compose down; return }
    $config = (docker @compose config --format json | Out-String) | ConvertFrom-Json -AsHashtable
    foreach ($s in $config.services.Values) {
        if ($s.privileged -or $s.network_mode -eq 'host' -or $s.devices) { throw 'Unsafe acceptance service.' }
        foreach ($p in $s.ports) { if ($p.host_ip -ne '127.0.0.1') { throw 'Non-loopback acceptance binding.' } }
    }
    docker @compose up -d
    $ready = $false
    for ($i=0;$i -lt 30;$i++) {
        try {
            $null = Invoke-RestMethod -Uri 'http://127.0.0.1:18080/fixture/health' -TimeoutSec 2 -NoProxy
            $null = Invoke-RestMethod -Uri 'http://127.0.0.1:18474/proxies' -TimeoutSec 2 -NoProxy
            $ready = $true; break
        } catch { Start-Sleep -Seconds 2 }
    }
    if (-not $ready) { throw 'Fixture protocols unavailable.' }
    $existing = Invoke-RestMethod -Uri 'http://127.0.0.1:18474/proxies' -NoProxy
    if ($existing.wiremock) {
        if ($existing.wiremock.upstream -ne 'wiremock:8080' -or $existing.wiremock.listen -ne '0.0.0.0:8081') { throw 'Unexpected existing proxy; reconcile.' }
    } else {
        $null = Invoke-RestMethod -Method Post -Uri 'http://127.0.0.1:18474/proxies' -ContentType 'application/json' -Body '{"name":"wiremock","listen":"0.0.0.0:8081","upstream":"wiremock:8080","enabled":true}' -NoProxy
    }
    Write-Host 'Synthetic API and fault proxy available on loopback. No core provider connected.'
} finally { Remove-Item Env:WIREMOCK_IMAGE,Env:TOXIPROXY_IMAGE -ErrorAction SilentlyContinue }
