#Requires -Version 7
# Validate tracked source and render the exact Desktop Compose overlays before expensive preparation.
# No provider starts, image pulls, builds or installation state changes.
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$files=@(git -C $root ls-files -- '*.ps1')
if (-not $files.Count) { throw 'No tracked PowerShell scripts found.' }
$failures=@(foreach ($file in $files) {
    $tokens=$null
    $errors=$null
    $null=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $file),[ref]$tokens,[ref]$errors)
    foreach ($errorItem in $errors) { "${file}:$($errorItem.Extent.StartLineNumber): $($errorItem.Message)" }
})
if ($failures.Count) { throw ("Infrastructure PowerShell syntax errors:" + [Environment]::NewLine + ($failures -join [Environment]::NewLine)) }
& (Join-Path $PSScriptRoot 'verify-infrastructure-catalogue.ps1')
$sources=Get-Content -LiteralPath (Join-Path $root 'desktop/images.sources.json') -Raw | ConvertFrom-Json -AsHashtable
$directory=Join-Path ([IO.Path]::GetTempPath()) "nuxt-layers-compose-preflight-$([guid]::NewGuid().ToString('N'))"
$null=New-Item -ItemType Directory -Path $directory
try {
    $values=[ordered]@{}
    foreach ($name in $sources.Keys) { if ($name -like '*_IMAGE') { $values[$name]=$sources[$name] } }
    $values.S3_RELAY_IMAGE=$sources.TRAEFIK_IMAGE
    $values.TEMPORAL_POSTGRES_IMAGE='nuxt-layers/postgres-base:local'
    $values.LOCAL_CONFIG_DIR=(Join-Path $directory 'development').Replace('\','/')
    $values.DESKTOP_SUPPORT_DIR=(Join-Path $directory 'support').Replace('\','/')
    $values.DESKTOP_CONFIG_DIR=(Join-Path $directory 'management').Replace('\','/')
    $values.DESKTOP_APP_BACKUP_DIR=(Join-Path $directory 'app-backup').Replace('\','/')
    $values.DESKTOP_TEMPORAL_BACKUP_DIR=(Join-Path $directory 'temporal-backup').Replace('\','/')
    foreach ($key in @('H1_MIGRATION','H1_EXECUTION','H1_VISIBILITY','COOLIFY_DB_PASSWORD','COOLIFY_REDIS_PASSWORD')) { $values[$key]='synthetic-compose-preflight-only' }
    foreach ($key in $values.Keys) { if (Test-Path "Env:$key") { throw "Unset $key before preparing infrastructure." } }
    $null=New-Item -ItemType Directory -Path $values.DESKTOP_CONFIG_DIR
    Set-Content -LiteralPath (Join-Path $values.DESKTOP_CONFIG_DIR 'coolify.env') -Value 'APP_ENV=production' -Encoding utf8
    $envFile=Join-Path $directory 'compose.env'
    @($values.Keys | ForEach-Object { "$_='$($values[$_])'" }) | Set-Content -LiteralPath $envFile -Encoding utf8
    function Render-Profile([string[]]$Files,[hashtable]$Expected) {
        $arguments=@('compose','--project-name','nuxt-layers-preflight','--env-file',$envFile)
        foreach ($file in $Files) { $arguments+=@('-f',(Join-Path $root $file)) }
        $rendered=(docker @arguments config --format json | Out-String) | ConvertFrom-Json -AsHashtable
        if (Compare-Object @($Expected.Keys | Sort-Object) @($rendered.services.Keys | Sort-Object)) { throw "Unexpected Compose services: $($Files -join ', ')" }
        foreach ($name in $Expected.Keys) {
            $service=$rendered.services[$name]
            if ($service.privileged -or $service.network_mode -eq 'host' -or $service.devices -or $service.restart -ne 'unless-stopped') { throw "Unsafe Compose service: $name" }
            $actual=@($service.ports | Where-Object { $_ } | ForEach-Object {
                if ($_.host_ip -ne '127.0.0.1') { throw "Non-loopback Compose port: $name" }
                "$($_.published):$($_.target)/$($_.protocol)"
            })
            if ($actual.Count -ne $Expected[$name].Count -or ($actual.Count -and (Compare-Object $actual $Expected[$name]))) { throw "Unexpected Compose ports: $name" }
        }
        return $rendered
    }
    $development=Render-Profile @('hosting/compose.local.yaml','desktop/compose.object-security.yaml','desktop/compose.backup.yaml','desktop/compose.backup.external.yaml','desktop/compose.backup.retention.yaml','desktop/compose.temporal-security.yaml','desktop/compose.temporal-current.yaml') @{
        'postgres-app'=@('5432:5432/tcp');'postgres-temporal'=@();temporal=@('7233:7233/tcp');jwks=@();seaweedfs=@();'seaweed-s3'=@('8333:8333/tcp');mailpit=@();'mailpit-smtp'=@('1025:1025/tcp')
    }
    foreach ($network in @('persistence','security','object-private','mail-private')) { if (-not $development.networks[$network].internal) { throw "Required private network: $network" } }
    if (@($development.services.seaweedfs.networks.Keys).Count -ne 1 -or -not $development.services.seaweedfs.networks.Contains('object-private') -or @($development.services.mailpit.networks.Keys).Count -ne 1 -or -not $development.services.mailpit.networks.Contains('mail-private')) { throw 'Raw provider administration bypass in Compose model.' }
    $support=Render-Profile @('desktop/compose.support.yaml','desktop/compose.administration.yaml') @{
        proxy=@('443:8443/tcp');dns=@('15353:53/tcp','15353:53/udp');site=@();pgadmin=@();'valkey-admin'=@();'seaweed-admin'=@();'application-relay'=@();'temporal-relay'=@();'control-relay'=@();'temporal-ui'=@();'temporal-ui-gateway'=@();'temporal-frontend-relay'=@()
    }
    foreach ($network in @('administration','temporal-ui-private')) { if (-not $support.networks[$network].internal) { throw "Required administration network: $network" } }
    foreach ($name in @('pgadmin','valkey-admin','temporal-ui')) { if (@($support.services[$name].networks.Keys).Count -ne 1) { throw "Unexpected administration network membership: $name" } }
    $management=Render-Profile @('desktop/compose.management.yaml') @{
        coolify=@('8000:8080/tcp','6001:6001/tcp','6002:6002/tcp');postgres=@();redis=@();'management-host'=@()
    }
    if (-not $management.networks.control.internal) { throw 'Management persistence must be private.' }
} finally { Remove-Item -LiteralPath $directory -Recurse -Force }
Write-Host 'PASS: tracked PowerShell syntax, infrastructure contracts, rendered Desktop Compose services, network boundaries and loopback ports. No provider started or image built.'
