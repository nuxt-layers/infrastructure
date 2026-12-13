#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$dir=Join-Path $base 'development'
$config=Get-Content -LiteralPath (Join-Path $base 'operations/maintenance.json') -Raw | ConvertFrom-Json -AsHashtable
$profilePath=Join-Path $dir 'object-control/profile.json'
if (-not $config.objectBackup) {
    if (Test-Path -LiteralPath $profilePath) { throw 'Existing automated object profile requires explicit reconciliation.' }
    return
}
. (Join-Path $PSScriptRoot 'desktop-object-guard.ps1')
$guard=Enter-DesktopObjectGuard $dir
try {
    if (Test-Path -LiteralPath (Join-Path $dir 'object-backup-restart-pending.json')) { throw 'Resolve previous manual restart intent first.' }
    $o=$config.objectBackup
    $repo=(Resolve-Path -LiteralPath $o.repositoryDirectory).Path
    $password=(Resolve-Path -LiteralPath $o.passwordFile).Path
    function Within([string]$Child,[string]$Parent) {
        $Child.Equals($Parent,[StringComparison]::OrdinalIgnoreCase) -or $Child.StartsWith($Parent.TrimEnd('\','/')+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)
    }
    foreach ($p in @($repo,$password)) {
        if ($p -match '[,\r\n"]' -or ((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe object repository path.' }
    }
    if (-not (Test-Path -LiteralPath $repo -PathType Container) -or -not (Test-Path -LiteralPath $password -PathType Leaf) -or (Within $repo $base) -or (Within $base $repo) -or (Within $password $base) -or (Within $password $repo)) { throw 'Independent repository and separate password required.' }
    $lock=Get-Content -LiteralPath $config.imageLock -Raw | ConvertFrom-Json -AsHashtable
    Assert-DesktopRuntimeImage $lock.RESTIC_IMAGE 'RESTIC_IMAGE'
    Ensure-DesktopRuntimeImage $lock.RESTIC_IMAGE 'RESTIC_IMAGE'
    $id=docker create --pull never --label 'nuxt-layers.scope=object-profile-probe' --network none --read-only --cap-drop ALL --security-opt no-new-privileges --tmpfs /tmp -e HOME=/tmp -e RESTIC_CACHE_DIR=/tmp/cache --mount "type=bind,src=$repo,dst=/backup,readonly" --mount "type=bind,src=$password,dst=/run/backup-password,readonly" $lock.RESTIC_IMAGE --password-file /run/backup-password -r /backup --no-lock snapshots --latest 1
    try {
        $mounts=@((docker inspect --format '{{json .Mounts}}' $id) | ConvertFrom-Json)
        $sources=@{}
        foreach ($target in @('/backup','/run/backup-password')) {
            $mount=@($mounts | Where-Object Destination -eq $target)
            if ($mount.Count -ne 1 -or $mount[0].Type -ne 'bind' -or $mount[0].RW -or $mount[0].Source -notmatch '^/(run/desktop/mnt/host|host_mnt)/[a-zA-Z]/[^,\r\n"]+$') { throw 'No verified daemon-visible Windows bind path.' }
            $sources[$target]=$mount[0].Source
        }
        docker start -a $id | Out-Null
        if ((docker inspect --format '{{.State.ExitCode}}' $id) -ne '0') { throw 'Repository is not readable with approved password.' }
    } finally { docker rm $id | Out-Null }
    $zone=[TimeZoneInfo]::Local.Id
    $iana=''
    if ([TimeZoneInfo]::TryConvertWindowsIdToIanaId($zone,[ref]$iana)) { $zone=$iana }
    if ($zone -notmatch '^[a-zA-Z0-9_+/-]+$') { throw 'Unsupported local time zone.' }
    $profile=[ordered]@{repository=$sources['/backup'];password=$sources['/run/backup-password'];resticImage=$lock.RESTIC_IMAGE;hour=[int]$o.hour;timeZone=$zone}
    . (Join-Path $PSScriptRoot 'desktop-backup-retention.ps1')
    $retention=Get-DesktopResticRetention $dir Objects
    if ($retention) { $profile.retentionDays=$retention.days; $profile.retentionMinimum=$retention.minimum }
    $json=$profile | ConvertTo-Json -Compress
    if (Test-Path -LiteralPath $profilePath) {
        if ((Get-Content -LiteralPath $profilePath -Raw).Trim() -cne $json) { throw 'Object profile changed; explicitly reconcile existing schedule before replacement.' }
    } else {
        [IO.File]::WriteAllText("$profilePath.next",$json)
        [IO.File]::Move("$profilePath.next",$profilePath)
    }
    Write-Host 'Approved local-time object snapshot schedule published; first scheduled backup and independent restoration remain required.'
} finally { Exit-DesktopObjectGuard $guard }
