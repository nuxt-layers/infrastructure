#Requires -Version 7
[CmdletBinding()]
param([switch]$PolicyOnly)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ((docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$project = 'nuxt-layers-development'
$expected = @{ 'postgres-app'=@('5432/tcp'); 'postgres-temporal'=@(); temporal=@('7233/tcp'); seaweedfs=@('8333/tcp'); mailpit=@('1025/tcp','8025/tcp') }
if (Test-Path (Join-Path $env:LOCALAPPDATA 'NuxtLayers/development/state/temporal-security-enabled')) { $expected.jwks = @() }
$seen = @{}
foreach ($id in @(docker ps -aq)) {
    $c = (docker inspect --format '{"project":{{json (index .Config.Labels "com.docker.compose.project")}},"service":{{json (index .Config.Labels "com.docker.compose.service")}},"host":{{json .HostConfig.NetworkMode}},"ports":{{json .HostConfig.PortBindings}},"all":{{json .HostConfig.PublishAllPorts}},"privileged":{{json .HostConfig.Privileged}},"running":{{json .State.Running}},"restart":{{json .HostConfig.RestartPolicy.Name}}}' $id | Out-String) | ConvertFrom-Json -AsHashtable
    if ($c.host -eq 'host' -or $c.all -or $c.privileged) { throw "Unsafe Desktop container configuration: $id" }
    foreach ($key in $c.ports.Keys) {
        foreach ($binding in $c.ports[$key]) {
            if ($binding.HostIp -notin @('127.0.0.1','::1')) { throw "Non-loopback Desktop binding: $id / $key" }
        }
    }
    if ($c.project -ne $project) { continue }
    $name = $c.service
    if (-not $expected.ContainsKey($name) -or $seen.ContainsKey($name)) { throw 'Unexpected or duplicate project service.' }
    $seen[$name] = $c
    $actual = @($c.ports.Keys | Where-Object { $c.ports[$_] })
    if ($actual.Count -ne $expected[$name].Count -or ($actual.Count -and (Compare-Object @($actual | Sort-Object) @($expected[$name] | Sort-Object)))) { throw "Unexpected project ports: $name" }
    foreach ($key in $actual) {
        $binding = @($c.ports[$key])
        if ($binding.Count -ne 1 -or $binding[0].HostIp -ne '127.0.0.1' -or $binding[0].HostPort -ne ($key -split '/')[0]) { throw "Unexpected project binding: $name / $key" }
    }
    if ($c.restart -ne 'unless-stopped') { throw "Unexpected restart policy: $name" }
}
$ports = @(5432,7233,8333,1025,8025,2375,2376)
foreach ($listener in @(Get-NetTCPConnection -State Listen | Where-Object { $_.LocalPort -in $ports })) {
    if ($listener.LocalPort -in @(2375,2376) -or $listener.LocalAddress -notin @('127.0.0.1','::1')) { throw "Unexpected Windows listener: $($listener.LocalAddress):$($listener.LocalPort)" }
}
Write-Host 'PASS: Desktop container and Windows TCP listener policy.'
if ($PolicyOnly) { return }
foreach ($name in $expected.Keys) {
    if (-not $seen.ContainsKey($name) -or -not $seen[$name].running) { throw "Service not running: $name" }
}
foreach ($port in @(5432,7233,8333,1025,8025)) {
    $client = [Net.Sockets.TcpClient]::new()
    try {
        $task = $client.ConnectAsync('127.0.0.1',$port)
        if (-not $task.Wait(3000) -or -not $client.Connected) { throw "Loopback endpoint unavailable: $port" }
    } finally { $client.Dispose() }
}
Write-Host 'PASS: all five expected loopback endpoints accept TCP connections.'
Write-Host 'UNKNOWN: service protocol readiness, external isolation, UDP, tunnels, recovery and consumer acceptance.'
