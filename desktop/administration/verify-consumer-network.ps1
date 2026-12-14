#Requires -Version 7
$ErrorActionPreference='Stop'
function Can-Connect([string]$Target,[int]$Port) {
    $client=[Net.Sockets.TcpClient]::new()
    try {
        $task=$client.ConnectAsync($Target,$Port)
        return ($task.Wait(2500) -and $client.Connected)
    } catch { return $false } finally { $client.Dispose() }
}
foreach ($entry in @(@{target='seaweedfs';port=8333},@{target='mailpit';port=1025})) {
    if (-not (Can-Connect $entry.target $entry.port)) { throw "Consumer protocol relay unavailable: $($entry.target):$($entry.port)" }
}
foreach ($entry in @(
    @{target='seaweedfs';ports=@(8080,8888,9333,12535,18080,18888,19333)},
    @{target='seaweedfs-backend';ports=@(8333,8080,8888,9333)},
    @{target='seaweed-admin';ports=@(12535)},
    @{target='mailpit';ports=@(8025)},
    @{target='mailpit-backend';ports=@(8025)},
    @{target='pgadmin';ports=@(80,443,8080)},
    @{target='valkey-admin';ports=@(8080)},
    @{target='temporal-ui';ports=@(8080)},
    @{target='temporal-ui-gateway';ports=@(8080)},
    @{target='control-relay';ports=@(5432,6379)}
)) {
    foreach ($port in $entry.ports) {
        if (Can-Connect $entry.target $port) { throw "Administration bypass from consumer network: $($entry.target):$port" }
    }
}
Write-Host 'PASS: original S3 and SMTP protocol relays reachable; raw provider and administration paths refused from the application network.'
