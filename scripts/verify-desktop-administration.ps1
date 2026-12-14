#Requires -Version 7
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
Assert-DesktopInfrastructureEngine
$dir=Join-Path $env:LOCALAPPDATA 'NuxtLayers/support'
$profile=Join-Path $dir 'administration/profile.json'
if (-not (Test-Path -LiteralPath $profile)) { throw 'Development administration profile not provisioned.' }
# curl validates the exact local TLS certificate without modifying browser trust.
$ca=Join-Path $dir 'authority/ca.crt'
$secret=[IO.File]::ReadAllText((Join-Path $dir 'administration/operator-password'))
if ($secret -notmatch '^[a-f0-9]{64}$') { throw 'Invalid local operator credential.' }
$credential=('user = "operator:{0}"' -f $secret)
foreach ($entry in @(@{host='pgadmin';path='/'},@{host='valkey-admin';path='/'},@{host='traefik';path='/dashboard/'},@{host='traefik';path='/api/overview'},@{host='seaweed-admin';path='/'},@{host='seaweed-filer';path='/'},@{host='seaweed-master';path='/'},@{host='seaweed-volume';path='/ui/index.html'},@{host='mailpit';path='/'},@{host='temporal-ui';path='/'},@{host='temporal-ui';path='/api/v1/namespaces/default'})) {
    $url="https://$($entry.host).development.test$($entry.path)"
    $resolve="$($entry.host).development.test:443:127.0.0.1"
    # Schannel cannot reach revocation data for the local development CA; trust remains pinned by --cacert.
    $common=@('--silent','--show-error','--noproxy','*','--ssl-no-revoke','--cacert',$ca,'--resolve',$resolve,'--max-time','15')
    $status=@('--output','NUL','--write-out','%{http_code}')
    $code=(curl.exe @common @status $url | Out-String).Trim()
    if ($code -cne '401') { throw "Unauthenticated administration route not refused: $($entry.host) ($code)" }
    $code=(curl.exe @common @status --user 'operator:invalid-verification-password' $url | Out-String).Trim()
    if ($code -cne '401') { throw "Invalid operator credential not refused: $($entry.host) ($code)" }
    # Keep the password out of process arguments, output and logs.
    $code=($credential | curl.exe --config - @common @status $url | Out-String).Trim()
    if ($code -notin @('200','301','302','303','307','308')) { throw "Authenticated administration route not available: $($entry.host) ($code)" }
    if ($entry.host -eq 'temporal-ui' -and $entry.path -eq '/api/v1/namespaces/default') {
        $namespace=($credential | curl.exe --config - @common --fail $url | Out-String) | ConvertFrom-Json
        if ($namespace.namespaceInfo.name -cne 'default' -and $namespace.namespace_info.name -cne 'default') { throw 'Temporal UI did not return the expected authenticated namespace.' }
    }
}
foreach ($name in @('pgadmin','valkey-admin','application-relay','temporal-relay','control-relay','seaweed-admin','temporal-ui','temporal-ui-gateway','temporal-frontend-relay')) {
    $ids=@(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-support' --filter "label=com.docker.compose.service=$name")
    if ($ids.Count -ne 1) { throw "Missing administration service: $name" }
    $c=@(docker inspect $ids[0] | ConvertFrom-Json -AsHashtable)[0]
    if ($c.HostConfig.Privileged -or $c.HostConfig.NetworkMode -eq 'host' -or $c.HostConfig.RestartPolicy.Name -ne 'unless-stopped' -or $c.HostConfig.PublishAllPorts -or ($c.HostConfig.PortBindings -and $c.HostConfig.PortBindings.Count)) { throw "Unsafe administration container: $name" }
    if ($name -eq 'temporal-ui' -and ($c.NetworkSettings.Networks.Count -ne 1 -or -not $c.NetworkSettings.Networks.'nuxt-layers-support_temporal-ui-private')) { throw 'Temporal UI bypass network.' }
    if ($name -in @('pgadmin','valkey-admin') -and ($c.NetworkSettings.Networks.Count -ne 1 -or -not $c.NetworkSettings.Networks.'nuxt-layers-support_administration')) { throw "Administration UI bypass network: $name" }
}
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$maintenance=Get-Content -LiteralPath (Join-Path $base 'operations/maintenance.json') -Raw | ConvertFrom-Json -AsHashtable
$lock=Get-Content -LiteralPath $maintenance.imageLock -Raw | ConvertFrom-Json -AsHashtable
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
Assert-DesktopRuntimeImage $lock.MAINTENANCE_IMAGE 'MAINTENANCE_IMAGE'
$probe=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '../desktop/administration/verify-consumer-network.ps1')).Path
docker run --rm --pull never --label 'nuxt-layers.scope=administration-acceptance' --network nuxt-layers-development_application --read-only --cap-drop ALL --security-opt no-new-privileges --memory 256m --pids-limit 64 --tmpfs '/tmp:rw,nosuid,nodev,size=16m' -e HOME=/tmp --mount "type=bind,src=$probe,dst=/probe.ps1,readonly" --entrypoint pwsh $lock.MAINTENANCE_IMAGE -NoLogo -NoProfile -NonInteractive -File /probe.ps1
Write-Host 'PASS: TLS, missing/invalid authentication refusal, operator routes, authenticated Temporal namespace and application-network isolation. Provider-specific sign-in, operations and restart acceptance remain independent.'
