#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]{0,30}$')][string]$Owner,
      [Parameter(Mandatory)][switch]$ConfirmStorageMaintenance)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if (-not $ConfirmStorageMaintenance) { throw 'Stop storage consumers before updating credentials.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
$configPath = Join-Path $dir 's3.json'
$guard = [IO.File]::Open((Join-Path $dir 'storage-provision.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $ids = @(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-development' --filter 'label=com.docker.compose.service=seaweedfs')
    if ($ids.Count -ne 1) { throw 'Exactly one running SeaweedFS required.' }
    $id = $ids[0]
    $target = Join-Path $dir "storage-owners/$Owner"
    if (Test-Path $target) { throw 'Existing owner configuration; reconcile explicitly.' }
    $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable
    $operator = @($config.identities | Where-Object name -eq 'local_operator')
    if ($operator.Count -ne 1 -or @($operator[0].credentials).Count -ne 1) { throw 'Unexpected S3 operator configuration.' }
    $name = "owner-$Owner"
    if (@($config.identities | Where-Object name -eq $name).Count) { throw 'Existing identity; reconcile explicitly.' }
    function New-Secret { [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant() }
    $bucket = "nl-$Owner"
    $consumer = @{accessKey=(New-Secret);secretKey=(New-Secret)}
    $null = New-Item -ItemType Directory -Path $target -Force
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    icacls $target /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    @{endpoint='http://127.0.0.1:8333';region='us-east-1';forcePathStyle=$true;bucket=$bucket;accessKeyId=$consumer.accessKey;secretAccessKey=$consumer.secretKey} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $target 'runtime.json') -Encoding utf8
    $inputJson = @{operator=$operator[0].credentials[0];consumer=$consumer;bucket=$bucket;probe=[guid]::NewGuid().ToString('N')} | ConvertTo-Json -Depth 5 -Compress
    $helper = Join-Path $root 'desktop/storage/provision.mjs'
    $inputJson | node $helper create
    # Persist the previous protected config for reconciliation; do not remove a bucket on failure.
    Copy-Item -LiteralPath $configPath -Destination (Join-Path $target 'previous-s3.json')
    $config.identities += @{name=$name;credentials=@($consumer);actions=@("Read:$bucket","Write:$bucket","List:$bucket")}
    # Preserve the existing bind-mounted file identity.
    [IO.File]::WriteAllText($configPath,($config | ConvertTo-Json -Depth 8))
    docker restart $id | Out-Null
    $ready = $false
    for ($i=0;$i -lt 30;$i++) {
        try {
            $tcp = [Net.Sockets.TcpClient]::new()
            try {
                $task = $tcp.ConnectAsync('127.0.0.1',8333)
                if ($task.Wait(2000) -and $tcp.Connected) { $ready = $true; break }
            } finally { $tcp.Dispose() }
        } catch { }
        Start-Sleep -Seconds 2
    }
    if (-not $ready) { throw 'Storage did not restart; preserve configuration for reconciliation.' }
    $inputJson | node $helper verify
    New-Item -ItemType File -Path (Join-Path $target 'verified') | Out-Null
    Write-Host "Scoped storage owner provisioned: $Owner. Runtime connection saved under $target."
} finally { $guard.Dispose() }
