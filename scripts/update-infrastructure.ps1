#Requires -Version 7
[CmdletBinding()]
param(
    [ValidateSet('Inventory','Reconcile','Prepare','Rehearse','Apply')][string]$Stage='Inventory',
    [ValidatePattern('^[a-z][a-z0-9-]{2,24}$')][string]$UpgradeId,
    [switch]$AcceptDatabaseRestart,
    [switch]$ConfirmWritersQuiesced,
    [switch]$ConfirmRestoreReviewed,
    [switch]$ConfirmIndependentRecoveryCopy,
    [switch]$AcceptReconciliation,
    [switch]$AcceptLocalResidualRisk,
    [switch]$AcceptManagementAuthority
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$project='nuxt-layers-development'
$dir=Join-Path $env:LOCALAPPDATA 'NuxtLayers/development'
foreach ($name in @('DOCKER_HOST','DOCKER_CONTEXT','COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_PROJECT_NAME','COMPOSE_ENV_FILES','LOCAL_CONFIG_DIR','SEAWEFS_IMAGE','MAILPIT_IMAGE','H1_MIGRATION','H1_EXECUTION','H1_VISIBILITY')) {
    if (Test-Path "Env:$name") { throw "Unset $name before using this command." }
}
if ((docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
function ImageId([string]$Reference) {
    $id=(docker image inspect --format '{{.Id}}' $Reference | Out-String).Trim()
    if ($id -notmatch '^sha256:[0-9a-f]{64}$') { throw 'Image identity unavailable.' }
    return $id
}
function Query([string]$Container,[string]$Database,[string]$Statement) {
    return (docker exec -u postgres $Container psql -X -At -U nuxt_bootstrap -d $Database -v ON_ERROR_STOP=1 -c $Statement | Out-String).Trim()
}
function LiveContainer {
    $ids=@(docker ps -q --filter "label=com.docker.compose.project=$project" --filter 'label=com.docker.compose.service=postgres-app')
    if ($ids.Count -ne 1) { throw 'Exactly one running application database required.' }
    return (docker inspect --format '{{.Id}}' $ids[0]).Trim()
}
if ($Stage -eq 'Inventory') {
    $projects=@('nuxt-layers-development','nuxt-layers-management','nuxt-layers-maintenance','nuxt-layers-support')
    # Select only installation-owned containers before inspecting metadata.
    $ids=@(
        foreach ($name in $projects) {
            docker ps -aq --filter "label=com.docker.compose.project=$name"
        }
        docker ps -aq --filter 'name=^/nuxt-layers-utc-witness$'
    ) | Sort-Object -Unique
    $containers=@(foreach ($id in $ids) {
        # Docker omits Health for containers without a configured health check.
        # index/with safely handles absent optional keys without exposing Config.Env.
        $c=(docker inspect --format '{"id":{{json .Id}},"name":{{json .Name}},"project":{{with index .Config "Labels"}}{{json (index . "com.docker.compose.project")}}{{else}}null{{end}},"service":{{with index .Config "Labels"}}{{json (index . "com.docker.compose.service")}}{{else}}null{{end}},"image":{{json .Config.Image}},"imageId":{{json .Image}},"state":{{json .State.Status}},"health":{{with index .State "Health"}}{{json (index . "Status")}}{{else}}null{{end}},"ports":{{json (index .HostConfig "PortBindings")}},"restart":{{json .HostConfig.RestartPolicy.Name}}}' $id | Out-String) | ConvertFrom-Json
        if ($c.project -in $projects -or $c.name -eq '/nuxt-layers-utc-witness') { $c }
    })
    foreach ($c in $containers) {
        if ($c.state -ne 'running') { continue }
        $probe=$null
        if ($c.service -in @('postgres','postgres-app','postgres-temporal')) { $probe=@('postgres','--version') }
        elseif ($c.service -eq 'redis') { $probe=if ($c.image -match '(^|/)valkey/') { @('valkey-server','--version') } else { @('redis-server','--version') } }
        elseif ($c.service -eq 'temporal') { $probe=@('temporal-server','--version') }
        elseif ($c.service -eq 'proxy') { $probe=@('traefik','version') }
        elseif ($c.service -eq 'dns') { $probe=@('coredns','-version') }
        if ($probe) {
            $version='unknown'
            try { $version=(docker exec $c.id @probe 2>$null | Out-String).Trim() } catch {}
            $c | Add-Member -NotePropertyName runtimeVersion -NotePropertyValue $version
        }
    }
    $app=$null
    try {
        $id=LiveContainer
        $app=[ordered]@{
            version=(Query $id nuxt_layers 'SHOW server_version')
            extensions=(Query $id nuxt_layers "SELECT coalesce(json_object_agg(extname,extversion),'{}'::json) FROM pg_extension") | ConvertFrom-Json
            preload=(Query $id nuxt_layers 'SHOW shared_preload_libraries')
            archiveMode=(Query $id postgres 'SHOW archive_mode')
            backupProfile=(Test-Path (Join-Path $dir 'backrest/enabled'))
            independentRepositoryConfigured=(Test-Path (Join-Path $dir 'backrest/repositories.env'))
        }
    } catch { $app=@{state='unknown';reason='Application database observation unavailable'} }
    [ordered]@{observedAt=[datetime]::UtcNow.ToString('o');containers=$containers;applicationDatabase=$app;upgradePending=(Test-Path (Join-Path $dir 'application-upgrade-pending.json'));qualification='Read-only inventory; no credentials or provider acceptance'} | ConvertTo-Json -Depth 8
    return
}
if ($Stage -eq 'Reconcile') {
    if (-not ($AcceptReconciliation -and $AcceptLocalResidualRisk -and $AcceptManagementAuthority)) { throw 'Explicit reconciliation, security and management approval required.' }
    if (Test-Path -LiteralPath (Join-Path $dir 'application-upgrade-pending.json')) { throw 'Pending upgrade recovery must be reconciled first.' }
    . (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
    $config=Get-DesktopMaintenanceConfiguration
    if (-not (Test-Path -LiteralPath (Join-Path $dir 'backrest/initial-backup-completed'))) { throw 'Initial backup integration incomplete; use the specific recovery procedure.' }
    & (Join-Path $PSScriptRoot 'start-desktop-stack.ps1') -ImageLock $config.imageLock -AcceptLocalResidualRisk -AcceptManagementAuthority
    Write-Host 'Existing pinned installation reconciled. No new provider version or schema migration selected.'
    return
}
if (-not $UpgradeId) { throw 'Supply a unique UpgradeId.' }
if (-not (Test-Path -LiteralPath (Join-Path $dir 'development.env') -PathType Leaf)) { throw 'Existing protected configuration required.' }
. (Join-Path $PSScriptRoot 'desktop-backup-repositories.ps1')
Assert-NoLegacyDesktopProfile $dir
foreach ($name in @('enabled','initial-backup-completed','package-version','app-password')) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir "backrest/$name") -PathType Leaf)) { throw 'Existing complete pgBackRest profile required.' }
}
$repositories=Get-DesktopBackupRepositories $dir
$package=(Get-Content -LiteralPath (Join-Path $dir 'backrest/package-version') -Raw).Trim()
if ($package -notmatch '^[0-9][0-9a-zA-Z.+:~-]*$') { throw 'Invalid recorded pgBackRest package version.' }
$revision=(git -C $root rev-parse HEAD).Trim()
if ($revision -notmatch '^[0-9a-f]{40}$' -or @(git -C $root status --porcelain).Count) { throw 'Use a clean reviewed repository checkout.' }
$pending=Join-Path $dir 'application-upgrade-pending.json'
$stateDir=Join-Path $dir 'application-upgrades'
$stateFile=Join-Path $stateDir "$UpgradeId.json"
$baseTag='nuxt-layers/postgres-extended:pg18-dev'
$appTag='nuxt-layers/desktop-app-backrest:local'
$candidateBase="nuxt-layers/postgres-extended:search-$UpgradeId"
$candidateApp="nuxt-layers/desktop-app-backrest:search-$UpgradeId"
$rollbackBase="nuxt-layers/postgres-extended:rollback-$UpgradeId"
$rollbackApp="nuxt-layers/desktop-app-backrest:rollback-$UpgradeId"
$guard=[IO.File]::Open((Join-Path $dir 'application-upgrade.lock'),'OpenOrCreate','ReadWrite','None')
function SaveState($Value) {
    $tmp="$stateFile.tmp"
    $Value | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $tmp -Encoding utf8
    Move-Item -LiteralPath $tmp -Destination $stateFile -Force
}
function NormalPath([string]$Value) {
    $v=$Value.Replace('\','/')
    if ($v -match '^/(?:run/desktop/mnt/host|host_mnt)/([a-zA-Z])/(.*)$') { $v=$Matches[1]+':/'+$Matches[2] }
    return $v.TrimEnd('/').ToLowerInvariant()
}
function MountIdentity([string]$Container) {
    $m=@((docker inspect --format '{{json .Mounts}}' $Container | Out-String | ConvertFrom-Json))
    $data=@($m | Where-Object Destination -eq '/var/lib/postgresql')
    $backup=@($m | Where-Object Destination -eq '/backup')
    $secret=@($m | Where-Object Destination -eq '/run/secrets/backrest_password')
    $bootstrap=@($m | Where-Object Destination -eq '/run/secrets/app_password')
    if ($m.Count -ne 4 -or $data.Count -ne 1 -or $data[0].Type -ne 'volume' -or $data[0].Name -ne ($project+'_app_data') -or -not $data[0].RW -or
        $backup.Count -ne 1 -or -not $backup[0].RW -or $secret.Count -ne 1 -or $secret[0].Type -ne 'bind' -or $secret[0].RW -or
        $bootstrap.Count -ne 1 -or $bootstrap[0].Type -ne 'bind' -or $bootstrap[0].RW) { throw 'Unexpected application data, backup or secret mounts.' }
    if ((NormalPath $secret[0].Source) -ne (NormalPath (Join-Path $dir 'backrest/app-password')) -or
        (NormalPath $bootstrap[0].Source) -ne (NormalPath (Join-Path $dir 'app-password'))) { throw 'Existing secret mount identity differs from protected configuration.' }
    if ($repositories) {
        if ($backup[0].Type -ne 'bind' -or (NormalPath $backup[0].Source) -ne (NormalPath $repositories.app)) { throw 'External backup path differs from protected configuration.' }
        $backupIdentity=NormalPath $backup[0].Source
    } else {
        if ($backup[0].Type -ne 'volume' -or $backup[0].Name -ne ($project+'_app_backup')) { throw 'Unexpected backup volume.' }
        $backupIdentity=$backup[0].Name
    }
    return [ordered]@{data=$data[0].Name;backupType=$backup[0].Type;backup=$backupIdentity}
}
function Source {
    $id=LiveContainer
    $image=(docker inspect --format '{{.Image}}' $id).Trim()
    if ((ImageId $appTag) -ne $image) { throw 'Active application image differs from canonical tag.' }
    if ((Query $id postgres "SELECT string_agg(datname,',' ORDER BY datname) FROM pg_database WHERE NOT datistemplate") -ne 'nuxt_layers,postgres') { throw 'Additional or unexpected databases require reviewed migration.' }
    $version=Query $id nuxt_layers "SELECT current_setting('server_version_num')"
    $vector=Query $id nuxt_layers "SELECT coalesce((SELECT extversion FROM pg_extension WHERE extname='vector'),'absent')"
    $bm25=Query $id nuxt_layers "SELECT coalesce((SELECT extversion FROM pg_extension WHERE extname='pg_textsearch'),'absent')"
    if ([int]$version -lt 180000 -or [int]$version -gt 180007 -or $vector -notin @('absent','0.8.2','0.8.7') -or $bm25 -notin @('absent','1.5.1','1.6.0','1.6.1') -or (Query $id postgres 'SHOW archive_mode') -ne 'on') { throw 'Unsupported database, extension or archive baseline.' }
    return [ordered]@{container=$id;image=$image;baseImage=(ImageId $baseTag);systemId=(Query $id postgres 'SELECT system_identifier FROM pg_control_system()');version=$version;vector=$vector;bm25=$bm25;mounts=(MountIdentity $id)}
}
function AssertSource($Expected) {
    $actual=Source
    foreach ($key in @('container','image','baseImage','systemId','version','vector','bm25')) {
        if ($actual[$key] -ne $Expected[$key]) { throw "Source changed since preparation: $key" }
    }
    foreach ($key in @('data','backupType','backup')) { if ($actual.mounts[$key] -ne $Expected.mounts[$key]) { throw 'Source mount changed.' } }
}
function AssertQuiescent([string]$Container) {
    if ((Query $Container postgres "SELECT count(*) FROM pg_stat_activity WHERE backend_type='client backend' AND pid<>pg_backend_pid() AND datname='nuxt_layers'") -ne '0') { throw 'Stop application clients and indexing workers.' }
    if ((Query $Container postgres "SELECT count(*) FROM cron.job WHERE active") -ne '0') { throw 'Active pg_cron jobs require operator suspension and a recorded reinstatement plan.' }
}
function ApplySql([string]$Container,[string]$Path) {
    Get-Content -Raw -LiteralPath (Join-Path $root $Path) | docker exec -i -u postgres $Container psql -X -U nuxt_bootstrap -d nuxt_layers -v ON_ERROR_STOP=1 | Out-Host
}
function ReconcileSearch([string]$Container) {
    if ((Query $Container nuxt_layers "SELECT current_setting('pg_textsearch.library_version',true)") -ne '1.6.1') { throw 'Unexpected BM25 loaded library.' }
    if ((Query $Container nuxt_layers "SELECT coalesce((SELECT extversion FROM pg_extension WHERE extname='vector'),'absent')") -eq '0.8.2') {
        ApplySql $Container 'postgres/migrations/004-upgrade-vector-0.8.7.sql'
    }
    if ((Query $Container nuxt_layers "SELECT coalesce((SELECT extversion FROM pg_extension WHERE extname='pg_textsearch'),'absent')") -ne 'absent') {
        ApplySql $Container 'postgres/migrations/005-upgrade-bm25-1.6.1.sql'
    }
    ApplySql $Container 'postgres/migrations/003-enable-search-extensions.sql'
    ApplySql $Container 'postgres/migrations/006-upgrade-pgmq-1.13.2.sql'
    ApplySql $Container 'postgres/verify-search.sql'
    if ((Query $Container nuxt_layers "SELECT count(*) FROM pg_extension WHERE extname='age' OR (extname='pgmq' AND extversion='1.13.2')") -ne '2' -or (Query $Container postgres "SELECT count(*) FROM pg_extension WHERE extname='pg_cron'") -ne '1') { throw 'Retained extension presence check failed.' }
}
try {
    if (Test-Path -LiteralPath $pending) { throw 'Earlier update requires explicit recovery/reconciliation. Do not recreate or retag databases.' }
    if ($Stage -eq 'Prepare') {
        if (Test-Path -LiteralPath $stateFile) { throw 'Upgrade identifier already exists.' }
        $source=Source
        foreach ($tag in @($candidateBase,$candidateApp,$rollbackBase,$rollbackApp)) {
            if (@(docker image ls --filter "reference=$tag" --format '{{.ID}}').Count) { throw "Existing upgrade tag: $tag" }
        }
        New-Item -ItemType Directory -Force -Path $stateDir | Out-Null
        docker image tag $source.baseImage $rollbackBase
        docker image tag $source.image $rollbackApp
        docker build -t $candidateBase (Join-Path $root 'postgres')
        docker build --build-arg "POSTGRES_BASE=$candidateBase" --build-arg "PGBACKREST_VERSION=$package" -t $candidateApp (Join-Path $root 'desktop/backup')
        $candidateId=ImageId $candidateApp
        $server=(docker run --rm --pull never --network none --entrypoint postgres $candidateId --version | Out-String).Trim()
        if ($server -notmatch '^postgres \(PostgreSQL\) 18\.7(?:\s|$)') { throw 'Unexpected candidate server version.' }
        SaveState ([ordered]@{stage='prepared';revision=$revision;source=$source;candidateBase=(ImageId $candidateBase);candidateApp=$candidateId;package=$package;preparedAt=[datetime]::UtcNow.ToString('o')})
        Write-Host "Prepared candidate $candidateId. No live services changed. Review build and package evidence before rehearsal."
        return
    }
    if (-not (Test-Path -LiteralPath $stateFile -PathType Leaf)) { throw 'Prepare the exact candidate first.' }
    $state=Get-Content -Raw -LiteralPath $stateFile | ConvertFrom-Json -AsHashtable
    if ($state.revision -ne $revision -or $state.package -ne $package -or (ImageId $candidateBase) -ne $state.candidateBase -or (ImageId $candidateApp) -ne $state.candidateApp -or (ImageId $rollbackBase) -ne $state.source.baseImage -or (ImageId $rollbackApp) -ne $state.source.image) { throw 'Reviewed revision, images or backup package changed.' }
    AssertSource $state.source
    if (-not $ConfirmWritersQuiesced -or -not $ConfirmIndependentRecoveryCopy) { throw 'Explicit quiescence and independent recovery custody acknowledgements required.' }
    AssertQuiescent $state.source.container
    if ($Stage -eq 'Rehearse') {
        if ($state.stage -ne 'prepared') { throw 'Rehearsal requires prepared candidate and unused restore identifiers.' }
        $oldRestore="old-$UpgradeId"; $newRestore="new-$UpgradeId"
        $started=[datetimeoffset]::UtcNow.ToUnixTimeSeconds()
        & (Join-Path $PSScriptRoot 'invoke-desktop-database-backup.ps1') -Operation Full -Scope Application | Out-Host
        $info=(docker exec -u postgres $state.source.container backrest --output=json info | Out-String) | ConvertFrom-Json
        $sets=@($info | Where-Object { $_.name -eq 'desktop' -and $_.status.code -eq 0 } | ForEach-Object { $_.backup } | Where-Object { $_.type -eq 'full' -and $_.timestamp.stop -ge $started } | Sort-Object { $_.timestamp.stop } -Descending)
        if (-not $sets.Count -or $sets[0].label -notmatch '^[0-9]{8}-[0-9]{6}F$') { throw 'Fresh full backup could not be identified.' }
        $set=$sets[0].label
        & (Join-Path $PSScriptRoot 'restore-desktop-database.ps1') -Scope Application -RestoreId $oldRestore -BackupSet $set -ImageId $state.source.image | Out-Host
        & (Join-Path $PSScriptRoot 'restore-desktop-database.ps1') -Scope Application -RestoreId $newRestore -BackupSet $set -ImageId $state.candidateApp | Out-Host
        $oldName="nl-restore-app-$oldRestore";$newName="nl-restore-app-$newRestore"
        foreach ($name in @($oldName,$newName)) {
            if ((Query $name postgres 'SELECT system_identifier FROM pg_control_system()') -ne $state.source.systemId) { throw 'Restore cluster identity mismatch.' }
        }
        ReconcileSearch $newName
        $state.stage='rehearsed';$state.backupSet=$set;$state.oldRestore=$oldName;$state.newRestore=$newName;$state.rehearsedAt=[datetime]::UtcNow.ToString('o')
        SaveState $state
        Write-Host 'Isolated old and candidate restores retained. Compare owner data and search results; keep writers stopped until Apply or abandonment.'
        return
    }
    if ($state.stage -ne 'rehearsed' -or -not $AcceptDatabaseRestart -or -not $ConfirmRestoreReviewed) { throw 'Successful rehearsal, owner logical review and explicit restart approval required.' }
    foreach ($name in @($state.oldRestore,$state.newRestore)) {
        if ((docker inspect --format '{{index .Config.Labels "nuxt-layers.scope"}}' $name).Trim() -ne 'isolated-restore' -or
            (docker inspect --format '{{.HostConfig.NetworkMode}}' $name).Trim() -ne 'none' -or
            (Query $name postgres 'SELECT system_identifier FROM pg_control_system()') -ne $state.source.systemId) { throw 'Isolated rehearsal evidence no longer available.' }
    }
    if ((docker inspect --format '{{.Image}}' $state.oldRestore).Trim() -ne $state.source.image -or (docker inspect --format '{{.Image}}' $state.newRestore).Trim() -ne $state.candidateApp) { throw 'Restore image identity changed.' }
    ApplySql $state.newRestore 'postgres/verify-search.sql'
    $backupGuard=[IO.File]::Open((Join-Path $dir 'backrest.lock'),'OpenOrCreate','ReadWrite','None')
    try {
        AssertSource $state.source
        AssertQuiescent $state.source.container
        docker exec -u postgres $state.source.container backrest check | Out-Host
        $info=(docker exec -u postgres $state.source.container backrest --output=json info | Out-String) | ConvertFrom-Json
        if (-not @($info | Where-Object { $_.name -eq 'desktop' -and $_.status.code -eq 0 } | ForEach-Object { $_.backup } | Where-Object label -eq $state.backupSet).Count) { throw 'Rehearsed backup set no longer available.' }
        $compose=@('compose','--project-name',$project,'--env-file',(Join-Path $dir 'development.env'),'-f',(Join-Path $root 'hosting/compose.local.yaml')) + @(Get-DesktopBackupOverlay $dir $root)
        if (Test-Path (Join-Path $dir 'temporal-security/enabled')) { $compose+=@('-f',(Join-Path $root 'desktop/compose.temporal-security.yaml')) }
        . (Join-Path $PSScriptRoot 'desktop-temporal-profile.ps1')
        $compose+=@(Get-DesktopCurrentTemporalOverlay $dir $root)
        $rendered=(docker @compose config --format json | Out-String) | ConvertFrom-Json -AsHashtable
        $svc=$rendered.services['postgres-app']
        $runtime=Get-Content -Raw -LiteralPath (Join-Path $root 'hosting/application-runtime.json') | ConvertFrom-Json -AsHashtable
        $expectedCommand=@($runtime.command)+@($runtime.archiveCommand)
        if (($svc.command | ConvertTo-Json -Compress) -ne ($expectedCommand | ConvertTo-Json -Compress) -or $svc.restart -ne $runtime.restart -or @($svc.networks.Keys).Count -ne 1 -or -not $svc.networks.Contains('application')) { throw 'Application DB runtime or network differs from shared profile.' }
        $vol=@($svc.volumes | Where-Object target -eq '/var/lib/postgresql')
        $repoMount=@($svc.volumes | Where-Object target -eq '/backup')
        $secret=@($svc.volumes | Where-Object target -eq '/run/secrets/backrest_password')
        $bootstrap=@($svc.volumes | Where-Object target -eq '/run/secrets/app_password')
        if ($svc.image -ne $appTag -or $svc.privileged -or $svc.network_mode -eq 'host' -or $svc.environment.POSTGRES_DB -ne 'nuxt_layers' -or $svc.environment.POSTGRES_USER -ne 'nuxt_bootstrap' -or
            $svc.command -notcontains 'archive_mode=on' -or $svc.command -notcontains 'shared_preload_libraries=pg_textsearch,pg_cron' -or
            @($svc.volumes).Count -ne 4 -or $vol.Count -ne 1 -or $vol[0].type -ne 'volume' -or $vol[0].read_only -or $rendered.volumes[$vol[0].source].name -ne $state.source.mounts.data -or
            $repoMount.Count -ne 1 -or $repoMount[0].read_only -or $repoMount[0].type -ne $state.source.mounts.backupType -or
            $secret.Count -ne 1 -or $secret[0].type -ne 'bind' -or -not $secret[0].read_only -or (NormalPath $secret[0].source) -ne (NormalPath (Join-Path $dir 'backrest/app-password')) -or
            $bootstrap.Count -ne 1 -or $bootstrap[0].type -ne 'bind' -or -not $bootstrap[0].read_only -or (NormalPath $bootstrap[0].source) -ne (NormalPath (Join-Path $dir 'app-password')) -or
            @($svc.ports).Count -ne 1 -or $svc.ports[0].host_ip -ne '127.0.0.1' -or "$($svc.ports[0].published)" -ne '5432' -or "$($svc.ports[0].target)" -ne '5432') { throw 'Rendered application configuration differs from accepted boundaries.' }
        if ($repositories) {
            if ((NormalPath $repoMount[0].source) -ne $state.source.mounts.backup) { throw 'Rendered backup path differs.' }
        } elseif ($rendered.volumes[$repoMount[0].source].name -ne $state.source.mounts.backup) { throw 'Rendered backup volume differs.' }
        Remove-Variable rendered,svc
        & (Join-Path $PSScriptRoot 'verify-development.ps1') -PolicyOnly | Out-Host
        # Persist recovery intent before changing canonical image tags or recreating a container.
        @{upgradeId=$UpgradeId;revision=$revision;backupSet=$state.backupSet;oldImage=$state.source.image;candidateImage=$state.candidateApp;at=[datetime]::UtcNow.ToString('o')} | ConvertTo-Json | Set-Content -LiteralPath $pending -Encoding utf8
        docker image tag $state.candidateBase $baseTag
        docker image tag $state.candidateApp $appTag
        docker @compose up -d --no-deps --force-recreate --no-build --pull never --wait --wait-timeout 180 postgres-app | Out-Host
        $id=LiveContainer
        if ((docker inspect --format '{{.Image}}' $id).Trim() -ne $state.candidateApp -or (Query $id postgres 'SELECT system_identifier FROM pg_control_system()') -ne $state.source.systemId) { throw 'Live image or database identity mismatch.' }
        $m=MountIdentity $id
        foreach ($key in @('data','backupType','backup')) { if ($m[$key] -ne $state.source.mounts[$key]) { throw 'Live mount changed.' } }
        AssertQuiescent $id
        ReconcileSearch $id
        docker exec -u postgres $id backrest check | Out-Host
        $state.stage='applied';$state.appliedAt=[datetime]::UtcNow.ToString('o');$state.appliedContainer=$id
        SaveState $state
        Remove-Item -LiteralPath $pending
        Write-Host 'Application database candidate applied. Owner functional, security, recovery and integration acceptance remain required before resuming consumers.'
    } catch {
        if (Test-Path -LiteralPath $pending) {
            Write-Warning 'Application update interrupted; keeping consumers stopped. Attempting to stop only the application database.'
            try {
                $ids=@(docker ps -q --filter "label=com.docker.compose.project=$project" --filter 'label=com.docker.compose.service=postgres-app')
                if ($ids.Count -eq 1) { docker stop $ids[0] | Out-Null }
            } catch { Write-Warning 'Could not stop application database; operator isolation required.' }
        }
        throw
    } finally { $backupGuard.Dispose() }
} finally { $guard.Dispose() }
