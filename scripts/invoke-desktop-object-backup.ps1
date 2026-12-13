#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,
      [Parameter(Mandatory)][string]$RepositoryDirectory,[Parameter(Mandatory)][string]$PasswordFile,
      [ValidateSet('Initialise','Backup','Check','Restore')][string]$Operation='Backup',
      [switch]$AcceptObjectDowntime,
      [ValidatePattern('^[a-z][a-z0-9-]{2,30}$')][string]$RestoreId,
      [ValidatePattern('^[a-f0-9]{8,64}$')][string]$Snapshot)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
foreach ($key in @('RESTIC_IMAGE','DOCKER_CLI_IMAGE')) {
    if ($lock[$key] -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') { throw "Reviewed image required: $key" }
}
$base = Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$dir = Join-Path $base 'development'
$repo = (Resolve-Path -LiteralPath $RepositoryDirectory).Path
$password = (Resolve-Path -LiteralPath $PasswordFile).Path
function Within([string]$Child,[string]$Parent) {
    $Child.Equals($Parent,[StringComparison]::OrdinalIgnoreCase) -or $Child.StartsWith($Parent.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)
}
if ((Within $repo $base) -or (Within $base $repo) -or (Within $password $repo) -or (Within $password $base)) { throw 'Keep the repository and recovery password separately from infrastructure state and each other.' }
if ((Get-Item -LiteralPath $repo).Attributes -band [IO.FileAttributes]::ReparsePoint -or (Get-Item -LiteralPath $password).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Reparse points are not supported for backup custody.' }
$common = @('run','--rm','--network','none','--memory','768m','--cpus','1','--pids-limit','128','--mount',"type=bind,src=$password,dst=/run/backup-password,readonly")
function Restic([string[]]$Mounts,[string[]]$Arguments) {
    docker @common @Mounts $lock.RESTIC_IMAGE --password-file /run/backup-password -r /backup @Arguments
}
$rwRepo = @('--mount',"type=bind,src=$repo,dst=/backup")
$roRepo = @('--mount',"type=bind,src=$repo,dst=/backup,readonly")
$tag = 'desktop-seaweedfs-v1'
if ($Operation -eq 'Initialise') {
    if (@(Get-ChildItem -LiteralPath $repo -Force).Count) { throw 'Initialisation requires an empty repository.' }
    Restic $rwRepo @('init')
    return
}
if ($Operation -eq 'Check') {
    Restic $rwRepo @('check','--read-data')
    return
}
. (Join-Path $PSScriptRoot 'desktop-object-guard.ps1')
$shared=Enter-DesktopObjectGuard $dir
try {
    $guard = [IO.File]::Open((Join-Path $dir 's3-provision.lock'),'OpenOrCreate','ReadWrite','None')
    try {
    if ($Operation -eq 'Backup') {
        if (Test-Path -LiteralPath (Join-Path $dir 'object-control/profile.json')) { throw 'Automatic object snapshot profile is active. Use the approved scheduled window; explicitly reconcile the profile before manual snapshots.' }
        if (-not $AcceptObjectDowntime) { throw 'Explicit maintenance-window approval is required for a consistent stopped-provider snapshot.' }
        $ids = @(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-development' --filter 'label=com.docker.compose.service=seaweedfs')
        if ($ids.Count -ne 1) { throw 'Exactly one running Desktop SeaweedFS service required.' }
        $id = $ids[0]
        $c = @(docker inspect $id | Out-String | ConvertFrom-Json)[0]
        $mount = @($c.Mounts | Where-Object Destination -eq '/data')
        if ($mount.Count -ne 1 -or $mount[0].Type -ne 'volume' -or $mount[0].Name -ne 'nuxt-layers-development_object_data' -or $c.Config.Image -notmatch '@sha256:[a-f0-9]{64}$') { throw 'Unexpected object volume or provider image.' }
        $marker=Join-Path $dir 'object-backup-restart-pending.json'
        if (Test-Path -LiteralPath $marker) { throw 'Previous object-service restart intent requires reconciliation.' }
        $volume = $mount[0].Name
        $config = Join-Path $dir 's3.json'
        $stage = Join-Path $dir ('object-snapshot-'+[guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $stage
        try {
            Copy-Item -LiteralPath $config -Destination (Join-Path $stage 's3.json')
            @{image=$c.Config.Image;format='seaweedfs-cold-v1';capturedAt=[datetime]::UtcNow.ToString('o')} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $stage 'manifest.json') -Encoding utf8
            @{containerId=$c.Id;image=$c.Config.Image;requestedAt=[datetime]::UtcNow.ToString('o')} | ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding utf8
            try {
                docker stop --time 90 $id | Out-Null
                $stopped = @(docker inspect $id | Out-String | ConvertFrom-Json)[0]
                if ($stopped.State.Running -or $stopped.State.OOMKilled -or $stopped.State.ExitCode -ne 0) { throw 'Provider did not confirm clean shutdown; no backup will be labelled consistent.' }
                if (@(docker ps -q --filter "volume=$volume").Count) { throw 'Another running container mounts the object data volume.' }
                $mounts = $rwRepo + @('--mount',"type=volume,src=$volume,dst=/objects,readonly",'--mount',"type=bind,src=$stage,dst=/metadata,readonly")
                Restic $mounts @('backup','--tag',$tag,'/objects','/metadata')
            } finally {
                docker start $id | Out-Null
                Remove-Item -LiteralPath $marker -Force
            }
        } finally { Remove-Item -LiteralPath $stage -Recurse -Force }
        . (Join-Path $PSScriptRoot 'desktop-backup-retention.ps1')
        $retention=Get-ApprovedManualResticRetention $dir Objects $repo $password
        if ($retention -and -not (Test-Path -LiteralPath (Join-Path $repo '.nuxt-layers-retention-hold'))) {
            Restic $rwRepo @('forget','--tag',$tag,'--group-by','paths','--keep-within',"$($retention.days)d",'--keep-last',"$($retention.minimum)",'--keep-tag','protected','--prune')
        }
        Write-Host 'Encrypted stopped-provider object snapshot completed; restoration and owner-level integrity remain unverified.'
        return
    }
    if (-not $RestoreId) { throw 'Independent RestoreId required.' }
    $target = "nl-object-restore-$RestoreId"
    if ($target -in @(docker volume ls --format '{{.Name}}') -or $target -in @(docker ps -a --format '{{.Names}}')) { throw 'Restore identifier already exists.' }
    docker volume create --label 'nuxt-layers.scope=isolated-object-restore' $target | Out-Null
    $selection = if ($Snapshot) { $Snapshot } else { 'latest' }
    $mounts = $rwRepo + @('--mount',"type=volume,src=$target,dst=/restore")
    Restic $mounts @('restore',$selection,'--tag',$tag,'--target','/restore','--verify')
    $manifest = (docker run --rm --network none --read-only --mount "type=volume,src=$target,dst=/restore,readonly" --entrypoint sh $lock.DOCKER_CLI_IMAGE -ec 'test -d /restore/objects; test -s /restore/metadata/s3.json; cat /restore/metadata/manifest.json' | Out-String) | ConvertFrom-Json
    if ($manifest.format -ne 'seaweedfs-cold-v1' -or $manifest.image -notmatch '^chrislusf/seaweedfs:[a-zA-Z0-9._-]+@sha256:[a-f0-9]{64}$') { throw 'Unsupported restored provider manifest; retain isolated volume.' }
    docker image inspect $manifest.image --format '{{.Id}}' | Out-Null
    # Isolated server uses the restored copy, never the live volume or network.
    $network = "$target-net"
    docker network create --internal --label 'nuxt-layers.scope=isolated-object-restore' $network | Out-Null
    docker run -d --name $target --network $network --network-alias seaweedfs --memory 1g --cpus 1 --pids-limit 256 --mount "type=volume,src=$target,dst=/restore" $manifest.image server -dir=/restore/objects -s3 -s3.config=/restore/metadata/s3.json -ip=seaweedfs -ip.bind=0.0.0.0 -master.volumeSizeLimitMB=128 | Out-Null
    Write-Host "Object snapshot restored and isolated provider started: $target on $network. No ports published; verify buckets, metadata and representative object hashes with an authorised restored scoped identity before promotion."
    Write-Host "After acceptance, remove only the isolated resources: docker rm -f $target; docker network rm $network; docker volume rm $target"
    } finally { $guard.Dispose() }
} finally { Exit-DesktopObjectGuard $shared }
