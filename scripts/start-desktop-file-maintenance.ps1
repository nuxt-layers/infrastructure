#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$dir=Join-Path $env:LOCALAPPDATA 'NuxtLayers/operations'
$config=Get-Content -LiteralPath (Join-Path $dir 'maintenance.json') -Raw | ConvertFrom-Json -AsHashtable
if (-not $config.fileBackup) { return }
. (Join-Path $PSScriptRoot 'desktop-file-maintenance-profile.ps1')
$p=Get-DesktopFileMaintenanceProfile $config $dir
$owner=Join-Path $dir 'file-maintenance-owner.json'
if (Test-Path -LiteralPath $owner) {
    $previous=Get-Content -LiteralPath $owner -Raw | ConvertFrom-Json
    if ($previous.fingerprint -cne $p.fingerprint -or $previous.version -ne 1) { throw 'File backup profile changed; explicit reconciliation required.' }
}
$null=New-Item -ItemType Directory -Force -Path $p.state
$script=Get-Content -LiteralPath (Join-Path $PSScriptRoot '../desktop/maintenance/file-backup-loop.sh') -Raw
$script=$script.Replace("`r`n","`n").Replace("`r","`n")
. (Join-Path $PSScriptRoot 'desktop-backup-retention.ps1')
$retention=Get-DesktopResticRetention (Join-Path (Split-Path -Parent $dir) 'development') Files
$retentionArgs=@()
if ($retention) { $retentionArgs=@('-e',"DESKTOP_RETENTION_DAYS=$($retention.days)",'-e',"DESKTOP_RETENTION_MINIMUM=$($retention.minimum)") }
$existing=@(docker ps -aq --filter "name=^/$($p.name)$")
if ($existing.Count) {
    $entry=@(docker inspect $existing[0] | Out-String | ConvertFrom-Json)[0]
    if ($existing.Count -ne 1 -or $entry.Config.Labels.'nuxt-layers.scope' -cne 'desktop-file-maintenance') { throw 'Unexpected existing file maintenance container.' }
    docker rm -f $existing[0] | Out-Null
}
@{version=1;fingerprint=$p.fingerprint} | ConvertTo-Json -Compress | Set-Content -LiteralPath $owner -Encoding utf8
docker run -d --name $p.name --label 'com.docker.compose.project=nuxt-layers-maintenance' --label 'com.docker.compose.service=file-backup' --label 'nuxt-layers.scope=desktop-file-maintenance' --restart unless-stopped --init --network none --read-only --cap-drop ALL --security-opt no-new-privileges --memory 512m --cpus 1 --pids-limit 128 --tmpfs '/tmp:rw,nosuid,nodev,size=128m' --log-opt max-size=10m --log-opt max-file=3 --mount "type=bind,src=$($p.source),dst=/source,readonly" --mount "type=bind,src=$($p.repository),dst=/backup" --mount "type=bind,src=$($p.password),dst=/run/backup-password,readonly" --mount "type=bind,src=$($p.state),dst=/state" @retentionArgs --entrypoint sh $p.image -ec $script | Out-Null
Write-Host 'Docker-owned file backup scheduler provisioned; first backup and restore evidence remain required.'
