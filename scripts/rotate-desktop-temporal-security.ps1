#Requires -Version 7
[CmdletBinding()]
param([ValidateSet('Leaves','Authority')][string]$Scope='Leaves',
      [switch]$AcceptTemporalRestart,[switch]$AcceptTrustChange)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptTemporalRestart -or ($Scope -eq 'Authority' -and -not $AcceptTrustChange)) { throw 'Explicit Temporal downtime and, for authority rotation, consumer trust-change approval required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or $env:COMPOSE_FILE -or $env:COMPOSE_PROJECT_NAME -or $env:COMPOSE_PROFILES -or $env:LOCAL_CONFIG_DIR -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Unmodified Docker Desktop Linux context required.' }
# JWT bind mounts are immutable for a worker lifetime. Remove the scoped
# worker before replacing signing keys; restart only after successful rotation.
if (@(docker ps -aq --filter 'label=nuxt-layers.scope=desktop-temporal-maintenance').Count) { throw 'Remove the Desktop Temporal maintenance container before rotation, then rerun start-desktop-token-maintenance.ps1 after successful rotation.' }
. (Join-Path $PSScriptRoot '../desktop/temporal/credentials.ps1')
. (Join-Path $PSScriptRoot '../desktop/temporal/rotation-stage.ps1')
$development=Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
$dir=Join-Path $development 'temporal-security'
if (-not (Test-Path (Join-Path $dir 'enabled'))) { throw 'Authenticated Temporal not provisioned.' }
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$guard=[IO.File]::Open((Join-Path $development 'temporal-security.lock'),'OpenOrCreate','ReadWrite','None')
$consumerGuard=$null
$operatorGuard=$null
try {
    $consumerGuard=[IO.File]::Open((Join-Path $dir 'consumers.lock'),'OpenOrCreate','ReadWrite','None')
    $operatorGuard=[IO.File]::Open((Join-Path $dir 'operator.lock'),'OpenOrCreate','ReadWrite','None')
    $marker=Join-Path $dir 'rotation-pending.json'
    if (Test-Path $marker) { throw 'Previous rotation is incomplete; preserve and reconcile before another rotation.' }
    $id=[guid]::NewGuid().ToString('N')
    $stage=Join-Path $development "temporal-rotation-$id"
    $previous=Join-Path $development "temporal-previous-$id"
    $null=New-Item -ItemType Directory -Path $stage,$previous
    New-DesktopTemporalRotationStage -Directory $dir -StageDirectory $stage -Scope $Scope
    $compose=@('compose','--project-name','nuxt-layers-development','--env-file',(Join-Path $development 'development.env'),'-f',(Join-Path $root 'hosting/compose.local.yaml'))
    . (Join-Path $PSScriptRoot 'desktop-backup-repositories.ps1')
    if (Test-Path (Join-Path $development 'backrest/enabled')) { $compose+=@(Get-DesktopBackupOverlay $development $root) }
    $compose+=@('-f',(Join-Path $root 'desktop/compose.temporal-security.yaml'))
    . (Join-Path $PSScriptRoot 'desktop-temporal-profile.ps1')
    $compose+=@(Get-DesktopCurrentTemporalOverlay $development $root)
    $state=@{scope=$Scope;rotationId=$id;previous=$previous;stage=$stage;requestedAt=[datetime]::UtcNow.ToString('o')}
    $state | ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding utf8
    $uiIds=@(docker ps -aq --filter 'label=com.docker.compose.project=nuxt-layers-support' --filter 'label=com.docker.compose.service=temporal-ui')
    if ($uiIds.Count -gt 1) { throw 'Unexpected Temporal UI container identity.' }
    if ($uiIds.Count) { docker stop $uiIds[0] | Out-Null }
    docker @compose stop temporal jwks
    $folders=@('authority','public','server','operator','consumers')
    if (Test-Path -LiteralPath (Join-Path $stage 'ui-client')) { $folders+=@('ui-client','ui-gateway') }
    foreach ($folder in $folders) {
        Copy-Item -LiteralPath (Join-Path $dir $folder) -Destination (Join-Path $previous $folder) -Recurse
        # Update in place: Windows lock files remain outside the mounted subdirectories.
        foreach ($file in Get-ChildItem -LiteralPath (Join-Path $stage $folder) -File -Recurse) {
            $relative=[IO.Path]::GetRelativePath($stage,$file.FullName)
            $target=Join-Path $dir $relative
            Copy-Item -LiteralPath $file.FullName -Destination "$target.next"
            [IO.File]::Move("$target.next",$target,$true)
        }
    }
    docker @compose up -d --no-deps --force-recreate --wait jwks
    docker @compose up -d --no-deps --force-recreate temporal
    # Release the operator lock before invoking the existing authenticated probe.
    $operatorGuard.Dispose();$operatorGuard=$null
    & (Join-Path $PSScriptRoot 'invoke-desktop-temporal-admin.ps1') -Namespace default -Operation Ensure
    if ($uiIds.Count) { docker start $uiIds[0] | Out-Null }
    Remove-Item -LiteralPath $marker -Force
    Remove-Item -LiteralPath $stage -Recurse -Force
    Write-Host "Temporal $Scope rotation applied and default namespace observed. Reconnect consumers using their updated certificate, CA and token files."
    Write-Host "Prior credentials retained under $previous for controlled recovery. Securely retire after acceptance."
} finally {
    if ($operatorGuard) { $operatorGuard.Dispose() }
    if ($consumerGuard) { $consumerGuard.Dispose() }
    $guard.Dispose()
}
