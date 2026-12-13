#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$support=Join-Path $base 'support'
$state=Join-Path $base 'operations/ingress-maintenance'
$null=New-Item -ItemType Directory -Force -Path $state
$image=Get-Content -LiteralPath (Join-Path $base 'operations/temporal-maintenance/image.txt') -Raw
Assert-DesktopRuntimeImage $image 'MAINTENANCE_IMAGE' 'mcr.microsoft.com/dotnet/sdk:10.0'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$mounts=@()
foreach ($m in @(
    @{source=$support;target='/support';ro=$false},
    @{source=$state;target='/state';ro=$false},
    @{source=(Join-Path $root 'scripts/configure-desktop-ingress.ps1');target='/worker/configure.ps1';ro=$true},
    @{source=(Join-Path $root 'desktop/maintenance/ingress-renewal-loop.ps1');target='/worker/loop.ps1';ro=$true}
)) {
    if (-not (Test-Path -LiteralPath $m.source) -or $m.source -match '[,\r\n"]' -or ((Get-Item -LiteralPath $m.source -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid ingress worker mount.' }
    $mode=if ($m.ro) { ',readonly' } else { '' }
    $mounts+=@('--mount',"type=bind,src=$($m.source),dst=$($m.target)$mode")
}
foreach ($file in @('authority/ca.crt','authority/ca.key','routes.json')) {
    if (-not (Test-Path -LiteralPath (Join-Path $support $file) -PathType Leaf)) { throw 'Existing ingress trust and registry required.' }
}
$name='nuxt-layers-desktop-ingress-maintenance'
$ids=@(docker ps -aq --filter "name=^/$name$")
if ($ids.Count) {
    $c=@(docker inspect $ids[0] | Out-String | ConvertFrom-Json)[0]
    if ($ids.Count -ne 1 -or $c.Config.Labels.'nuxt-layers.scope' -cne 'desktop-ingress-maintenance') { throw 'Unexpected ingress worker identity.' }
    docker stop --time 60 $ids[0] | Out-Null
    docker rm $ids[0] | Out-Null
}
$guard=Join-Path $support 'routes-write.guard'
if ((Test-Path -LiteralPath $guard) -and [IO.File]::ReadAllText($guard) -cne 'worker') { throw 'Host or unowned ingress writer guard remains; reconcile interrupted writes before starting worker.' }
$status=Join-Path $state 'status.json'
if (Test-Path -LiteralPath $status) { Remove-Item -LiteralPath $status -Force }
docker run -d --pull never --name $name --label 'com.docker.compose.project=nuxt-layers-maintenance' --label 'com.docker.compose.service=ingress-renewal' --label 'nuxt-layers.scope=desktop-ingress-maintenance' --restart unless-stopped --init --network none --read-only --cap-drop ALL --security-opt no-new-privileges --memory 512m --cpus 1 --pids-limit 128 --tmpfs '/tmp:rw,nosuid,nodev,size=64m' -e HOME=/tmp -e POWERSHELL_TELEMETRY_OPTOUT=1 -e DOTNET_CLI_TELEMETRY_OPTOUT=1 -e NUXT_LAYERS_INGRESS_WORKER=1 --log-opt max-size=10m --log-opt max-file=3 @mounts --entrypoint pwsh $image -NoLogo -NoProfile -NonInteractive -File /worker/loop.ps1 | Out-Null
for ($i=0;$i -lt 60;$i++) {
    if (Test-Path -LiteralPath $status) {
        $r=Get-Content -LiteralPath $status -Raw | ConvertFrom-Json
        if ($r.state -ne 'desired-written-not-protocol-verified') { throw 'Ingress renewal worker has degraded evidence.' }
        Write-Host 'Docker-owned ingress leaf renewal observed. Verify applied TLS separately.'
        return
    }
    Start-Sleep -Seconds 1
}
throw 'No first ingress maintenance observation.'
