#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$security=Join-Path $base 'development/temporal-security'
if (-not (Test-Path (Join-Path $security 'enabled')) -or (Test-Path (Join-Path $security 'rotation-pending.json'))) { throw 'Temporal security must be provisioned without pending rotation.' }
$state=Join-Path $base 'operations/temporal-maintenance'
$null=New-Item -ItemType Directory -Force -Path $state
$lockPath=Join-Path $state 'image.txt'
# Microsoft provides PowerShell in its official .NET SDK image. Resolve
# the reviewed local-development stream once; never silently advance it.
$source='mcr.microsoft.com/dotnet/sdk:10.0'
$maintenance=Get-Content -LiteralPath (Join-Path $base 'operations/maintenance.json') -Raw | ConvertFrom-Json
$reviewed=Get-Content -LiteralPath $maintenance.imageLock -Raw | ConvertFrom-Json
if ($reviewed.MAINTENANCE_IMAGE) { Assert-DesktopRuntimeImage $reviewed.MAINTENANCE_IMAGE 'MAINTENANCE_IMAGE' 'mcr.microsoft.com/dotnet/sdk:10.0' }
if ($reviewed.MAINTENANCE_IMAGE -and -not (Test-Path -LiteralPath $lockPath)) { Set-Content -LiteralPath $lockPath -Value $reviewed.MAINTENANCE_IMAGE -NoNewline }
if (-not (Test-Path -LiteralPath $lockPath)) {
    $description=docker buildx imagetools inspect $source | Out-String
    $match=[regex]::Match($description,'(?m)^Digest:\s+(sha256:[a-f0-9]{64})\s*$')
    if (-not $match.Success) { throw 'Cannot resolve the maintenance runtime digest.' }
    Set-Content -LiteralPath $lockPath -Value "$source@$($match.Groups[1].Value)" -NoNewline
}
$image=Get-Content -LiteralPath $lockPath -Raw
if ($reviewed.MAINTENANCE_IMAGE -and $image -ne $reviewed.MAINTENANCE_IMAGE) { throw 'Maintenance runtime differs from installed lock; explicit upgrade required.' }
Ensure-DesktopRuntimeImage $image 'MAINTENANCE_IMAGE' 'mcr.microsoft.com/dotnet/sdk:10.0'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$name='nuxt-layers-desktop-temporal-maintenance'
$mounts=@()
foreach ($m in @(
    @{source=(Join-Path $security 'authority/jwt.crt');target='/signer/jwt.crt';ro=$true},
    @{source=(Join-Path $security 'authority/jwt.key');target='/signer/jwt.key';ro=$true},
    @{source=(Join-Path $security 'consumers');target='/consumers';ro=$false},
    @{source=$state;target='/state';ro=$false},
    @{source=(Join-Path $root 'desktop/temporal/credentials.ps1');target='/worker/credentials.ps1';ro=$true},
    @{source=(Join-Path $root 'desktop/maintenance/temporal-token-loop.ps1');target='/worker/loop.ps1';ro=$true}
)) {
    if (-not (Test-Path -LiteralPath $m.source) -or $m.source -match '[,\r\n"]' -or ((Get-Item -LiteralPath $m.source -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid maintenance bind source.' }
    $mode=if ($m.ro) { ',readonly' } else { '' }
    $mounts+=@('--mount',"type=bind,src=$($m.source),dst=$($m.target)$mode")
}
if ($reviewed.TEMPORAL_UI_IMAGE) {
    $gateway=Join-Path $security 'ui-gateway'
    if (-not (Test-Path -LiteralPath $gateway -PathType Container) -or $gateway -match '[,\r\n"]' -or ((Get-Item -LiteralPath $gateway -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid Temporal UI renewal directory.' }
    $mounts+=@('--mount',"type=bind,src=$gateway,dst=/ui-gateway")
}
$existing=@(docker ps -aq --filter "name=^/$name$")
if ($existing.Count) {
    $entry=@(docker inspect $existing[0] | Out-String | ConvertFrom-Json)[0]
    if ($existing.Count -ne 1 -or $entry.Config.Labels.'nuxt-layers.scope' -cne 'desktop-temporal-maintenance') { throw 'Unexpected existing container identity.' }
    docker rm -f $existing[0] | Out-Null
}
$status=Join-Path $state 'status.json'
if (Test-Path -LiteralPath $status) { Remove-Item -LiteralPath $status -Force }
docker run -d --pull never --name $name --label 'com.docker.compose.project=nuxt-layers-maintenance' --label 'com.docker.compose.service=temporal-token-renewal' --label 'nuxt-layers.scope=desktop-temporal-maintenance' --restart unless-stopped --init --network none --read-only --cap-drop ALL --security-opt no-new-privileges --memory 512m --cpus 1 --pids-limit 128 --tmpfs '/tmp:rw,nosuid,nodev,size=64m' -e HOME=/tmp -e POWERSHELL_TELEMETRY_OPTOUT=1 -e DOTNET_CLI_TELEMETRY_OPTOUT=1 --log-opt max-size=10m --log-opt max-file=3 @mounts --entrypoint pwsh $image -NoLogo -NoProfile -NonInteractive -File /worker/loop.ps1 | Out-Null
for ($i=0;$i -lt 60;$i++) {
    if (Test-Path -LiteralPath $status) {
        $result=Get-Content -LiteralPath $status -Raw | ConvertFrom-Json
        if ($result.state -ne 'observed') { throw 'Temporal credential maintenance is degraded; inspect its redacted status.' }
        Write-Host 'Docker-owned Temporal credential renewal observed.'
        return
    }
    Start-Sleep -Seconds 1
}
throw 'No first Temporal maintenance observation. Inspect container state; no readiness inferred.'
