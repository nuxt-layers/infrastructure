#Requires -Version 7
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$dir=Join-Path $env:LOCALAPPDATA 'NuxtLayers/support'
$profile=Join-Path $dir 'administration/profile.json'
if (-not (Test-Path -LiteralPath $profile)) { throw 'Development administration profile not provisioned.' }
# curl validates the private ingress CA and uses the exact route without changing machine trust or DNS.
$ca=Join-Path $dir 'authority/ca.crt'
foreach ($entry in @(@{host='pgadmin';path='/'},@{host='valkey-admin';path='/'},@{host='traefik';path='/dashboard/'},@{host='traefik';path='/api/overview'},@{host='seaweed-admin';path='/'},@{host='seaweed-filer';path='/'},@{host='seaweed-master';path='/'},@{host='seaweed-volume';path='/ui/index.html'},@{host='mailpit';path='/'},@{host='temporal-ui';path='/'},@{host='temporal-ui';path='/api/v1/namespaces/default'})) {
    $url="https://$($entry.host).development.test$($entry.path)"
    $resolve="$($entry.host).development.test:443:127.0.0.1"
    $common=@('--silent','--show-error','--noproxy','*','--cacert',$ca,'--resolve',$resolve,'--max-time','15','--output','NUL','--write-out','%{http_code}')
    $code=(curl.exe @common $url | Out-String).Trim()
    if ($code -cne '401') { throw "Unauthenticated administration route not refused: $($entry.host) ($code)" }
    # Use curl's config on stdin so credentials do not enter process arguments.
    $secret=[IO.File]::ReadAllText((Join-Path $dir 'administration/operator-password'))
    if ($secret -notmatch '^[a-f0-9]{64}$') { throw 'Invalid local operator credential.' }
    $code=(('user = "operator:{0}"' -f $secret) | curl.exe --config - @common $url | Out-String).Trim()
    if ($code -notin @('200','301','302','303','307','308')) { throw "Authenticated administration route not available: $($entry.host) ($code)" }
}
foreach ($name in @('pgadmin','valkey-admin','application-relay','temporal-relay','control-relay','seaweed-admin','temporal-ui','temporal-ui-gateway','temporal-frontend-relay')) {
    $ids=@(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-support' --filter "label=com.docker.compose.service=$name")
    if ($ids.Count -ne 1) { throw "Missing administration service: $name" }
    $c=(docker inspect $ids[0] | ConvertFrom-Json)[0]
    if ($c.HostConfig.Privileged -or $c.HostConfig.NetworkMode -eq 'host' -or $c.HostConfig.RestartPolicy.Name -ne 'unless-stopped' -or @($c.HostConfig.PortBindings.PSObject.Properties).Count) { throw "Unsafe administration container: $name" }
    if ($name -eq 'temporal-ui' -and (@($c.NetworkSettings.Networks.PSObject.Properties.Name).Count -ne 1 -or -not $c.NetworkSettings.Networks.'nuxt-layers-support_temporal-ui-private')) { throw 'Temporal UI bypass network.' }
    if ($name -in @('pgadmin','valkey-admin') -and (@($c.NetworkSettings.Networks.PSObject.Properties.Name).Count -ne 1 -or -not $c.NetworkSettings.Networks.'nuxt-layers-support_administration')) { throw "Administration UI bypass network: $name" }
}
Write-Host 'PASS: TLS, unauthenticated refusal, authenticated route responses and administration container confinement. Actual provider sign-in, operations and restart acceptance remain independent.'
