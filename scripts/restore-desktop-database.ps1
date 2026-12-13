#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Application','Temporal')][string]$Scope,
      [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]{2,30}$')][string]$RestoreId,
      [ValidatePattern('^[0-9]{8}-[0-9]{6}F(?:_[0-9]{8}-[0-9]{6}[DI])?$')][string]$BackupSet,
      [ValidatePattern('^sha256:[0-9a-f]{64}$')][string]$ImageId,
      [string]$RecoveryRepository,[string]$RecoveryPasswordFile)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
. (Join-Path $PSScriptRoot 'desktop-backup-repositories.ps1')
$external=[bool]($RecoveryRepository -or $RecoveryPasswordFile)
if ($external) {
    if (-not ($RecoveryRepository -and $RecoveryPasswordFile -and $ImageId -and $BackupSet)) { throw 'External restore requires exact repository, separate key, reviewed image and backup set.' }
    $repository=Resolve-IndependentInfrastructureDirectory $RecoveryRepository (Get-DesktopInfrastructureRoot)
    $secret=(Resolve-Path -LiteralPath $RecoveryPasswordFile).Path
    $keyParent=Resolve-IndependentInfrastructureDirectory (Split-Path -Parent $secret) (Get-DesktopInfrastructureRoot)
    if (-not (Test-Path -LiteralPath $secret -PathType Leaf) -or ((Get-Item -LiteralPath $secret -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) -or (Test-InfrastructurePathWithin $secret $repository) -or (Test-InfrastructurePathWithin $repository $keyParent)) { throw 'Separate protected recovery key required.' }
    $recoveryGuard=Join-Path (Get-DesktopInfrastructureRoot) 'dependencies'
    New-Item -ItemType Directory -Force -Path $recoveryGuard | Out-Null
    $guard=[IO.File]::Open((Join-Path $recoveryGuard 'external-restore.lock'),'OpenOrCreate','ReadWrite','None')
} else {
    if (-not (Test-Path (Join-Path $dir 'backrest/enabled'))) { throw 'Backup is not enabled.' }
    Assert-NoLegacyDesktopProfile $dir
    $guard=[IO.File]::Open((Join-Path $dir 'backrest.lock'),'OpenOrCreate','ReadWrite','None')
}
$retentionGuard=$null
$recovered=$false
try {
    $kind = if ($Scope -eq 'Application') { 'app' } else { 'temporal' }
    $user = if ($Scope -eq 'Application') { 'nuxt_bootstrap' } else { 'temporal_bootstrap' }
    $image = "nuxt-layers/desktop-$kind-backrest:local"
    if ($ImageId) {
        if ((docker image inspect --format '{{.Id}}' $ImageId).Trim() -ne $ImageId) { throw 'Reviewed local restore image required.' }
        $image=$ImageId
    }
    $repo = "nuxt-layers-development_${kind}_backup"
    $target = "nl-restore-$kind-$RestoreId"
    if ($target -in @(docker volume ls --format '{{.Name}}') -or $target -in @(docker ps -a --format '{{.Names}}')) { throw 'Restore identifier already exists; choose an independent target.' }
    if ($external) {
        $repositoryMount="type=bind,src=$repository,dst=/backup,readonly"
    } else {
        $secret=Join-Path $dir "backrest/$kind-password"
        if (-not (Test-Path -LiteralPath $secret -PathType Leaf)) { throw 'Backup credentials unavailable.' }
        $repositories=Get-DesktopBackupRepositories $dir
        if ($repositories) {
            . (Join-Path $PSScriptRoot 'desktop-backup-retention.ps1')
            if (Get-DesktopBackupRetention $dir) {
                $guardMount="type=bind,src=$($repositories[$kind]),dst=/backup"
                # mkdir in the same mounted repository namespace is exclusive.
                docker run --rm --pull never --network none --user postgres --mount $guardMount --entrypoint /bin/sh $image -ec 'mkdir /backup/.nuxt-layers-retention.guard' | Out-Null
                $retentionGuard=$guardMount
            }
        }
        if ($repositories) { $repositoryMount="type=bind,src=$($repositories[$kind]),dst=/backup,readonly" }
        else {
            docker volume inspect $repo --format '{{.Name}}' | Out-Null
            $repositoryMount="type=volume,src=$repo,dst=/backup,readonly"
        }
    }
    docker volume create --label 'nuxt-layers.scope=isolated-restore' $target | Out-Null
    $mounts = @('--network','none','--mount',"type=volume,src=$target,dst=/var/lib/postgresql", '--mount',$repositoryMount, '--mount',"type=bind,src=$secret,dst=/run/secrets/backrest_password,readonly")
    docker run --rm --pull never @mounts --entrypoint /bin/sh $image -ec 'mkdir -p /var/lib/postgresql/18/docker; chown -R postgres:postgres /var/lib/postgresql; chmod 700 /var/lib/postgresql/18/docker'
    $args = @('--type=immediate','--target-action=promote')
    if ($BackupSet) { $args += "--set=$BackupSet" }
    docker run --rm --pull never @mounts --user postgres --entrypoint /usr/local/bin/backrest $image @args restore
    # The generated restore command invokes pgBackRest directly. Supply its
    # cipher secret to the isolated PostgreSQL process without a command-line value.
    $server = @('postgres','-c','archive_mode=off','-c','listen_addresses=','-c','restore_command=backrest archive-get %f %p')
    if ($Scope -eq 'Application') { $server += @('-c','shared_preload_libraries=pg_textsearch,pg_cron','-c','cron.database_name=postgres','-c','cron.use_background_workers=on','-c','cron.launch_active_jobs=off') }
    docker run -d --pull never --name $target --label 'nuxt-layers.scope=isolated-restore' @mounts --entrypoint /bin/sh $image -ec 'export PGBACKREST_REPO1_CIPHER_PASS="$(cat /run/secrets/backrest_password)"; exec docker-entrypoint.sh "$@"' sh @server | Out-Null
    $ready = $false
    for ($i=0;$i -lt 60;$i++) {
        try {
            $state = (docker exec -u postgres $target psql -X -At -U $user -d postgres -v ON_ERROR_STOP=1 -c 'SELECT NOT pg_is_in_recovery()' 2>$null | Out-String).Trim()
            if ($state -eq 't') { $ready = $true; break }
        } catch {}
        Start-Sleep -Seconds 2
    }
    if (-not $ready) { throw "Restore did not reach consistency; preserve isolated container $target and inspect it." }
    docker exec -u postgres $target psql -X -At -U $user -d postgres -v ON_ERROR_STOP=1 -c "SELECT datname FROM pg_database WHERE NOT datistemplate ORDER BY datname"
    $recovered=$true
    Write-Host "Recovered consistent snapshot in isolated container and volume $target. Owner logical verification required. No live database changed or promoted."
    Write-Host "After acceptance, stop and explicitly remove the isolated container and volume: docker rm -f $target; docker volume rm $target"
} finally {
    try {
        if ($retentionGuard) {
            if ($recovered) { docker run --rm --pull never --network none --user postgres --mount $retentionGuard --entrypoint /bin/sh $image -ec 'rmdir /backup/.nuxt-layers-retention.guard' | Out-Null }
            else { Write-Warning 'Recovery did not finish; expiry remains blocked by the repository guard. Reconcile the isolated restore before releasing it.' }
        }
    } finally { $guard.Dispose() }
}
