#Requires -Version 7
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$observations = [ordered]@{observedAt=[datetime]::UtcNow.ToString('o');containers=@();protocols=@();issues=@()}
try {
    $observations.containers = @((& (Join-Path $PSScriptRoot 'get-desktop-status.ps1') | ConvertFrom-Json))
    foreach ($service in $observations.containers) {
        if ($service.state -in @('unknown','missing','unavailable','degraded')) { $observations.issues += "$($service.project)/$($service.service): $($service.state)" }
    }
    foreach ($probe in @(@{name='mailpit';uri='http://127.0.0.1:8025/api/v1/messages'},@{name='coolify';uri='http://127.0.0.1:8000/api/health'})) {
        try {
            $null = Invoke-WebRequest -Uri $probe.uri -NoProxy -TimeoutSec 5
            $observations.protocols += @{name=$probe.name;state='responding'}
        } catch {
            $observations.protocols += @{name=$probe.name;state='unavailable'}
            $observations.issues += "$($probe.name) protocol unavailable"
        }
    }
    foreach ($service in @('postgres-app','postgres-temporal')) {
        try {
            $ids = @(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-development' --filter "label=com.docker.compose.service=$service")
            if ($ids.Count -ne 1) { throw 'Unexpected database container count' }
            docker exec $ids[0] pg_isready -h 127.0.0.1 | Out-Null
            $observations.protocols += @{name=$service;state='responding'}
        } catch { $observations.issues += "$service protocol unavailable" }
    }
    foreach ($file in @('support/certificates/ingress.crt','development/temporal-security/server/frontend.crt','development/temporal-security/server/internode.crt')) {
        $path = Join-Path $dir $file
        if (Test-Path -LiteralPath $path) {
            $cert = [Security.Cryptography.X509Certificates.X509Certificate2]::CreateFromPemFile($path)
            try { if ($cert.NotAfter.ToUniversalTime() -lt [datetime]::UtcNow.AddDays(14)) { $observations.issues += "Certificate renewal due: $file" } } finally { $cert.Dispose() }
        }
    }
} catch { $observations.issues += 'Infrastructure observation failed' }
$observations | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $dir 'monitor-status.json') -Encoding utf8
if ($observations.issues.Count) { throw ($observations.issues -join '; ') }
