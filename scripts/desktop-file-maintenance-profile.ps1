. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
#Requires -Version 7
# Dot-source only. No Docker invocation or mutation in these helpers.
function Get-DesktopFileMaintenanceProfile([hashtable]$Config,[string]$OperationsDirectory) {
    if (-not $Config.fileBackup) { throw 'File backup is not configured.' }
    $lock = Get-Content -LiteralPath $Config.imageLock -Raw | ConvertFrom-Json -AsHashtable
    Assert-DesktopRuntimeImage $lock.RESTIC_IMAGE 'RESTIC_IMAGE'
    $f = $Config.fileBackup
    $source = (Resolve-Path -LiteralPath $f.sourceDirectory).Path
    $repo = (Resolve-Path -LiteralPath $f.repositoryDirectory).Path
    $password = (Resolve-Path -LiteralPath $f.passwordFile).Path
    $state = Join-Path $OperationsDirectory 'file-maintenance'
    function Within([string]$Child,[string]$Parent) {
        $Child.Equals($Parent,[StringComparison]::OrdinalIgnoreCase) -or
        $Child.StartsWith($Parent.TrimEnd('\','/')+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)
    }
    foreach ($p in @($source,$repo,$password)) {
        if ($p -match '[,\r\n"]' -or ((Get-Item -LiteralPath $p).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe file maintenance mount path.' }
    }
    if (-not (Test-Path -LiteralPath $source -PathType Container) -or -not (Test-Path -LiteralPath $repo -PathType Container) -or -not (Test-Path -LiteralPath $password -PathType Leaf)) { throw 'File maintenance requires existing source, repository and password file.' }
    if ((Within $repo $source) -or (Within $source $repo) -or (Within $password $source) -or (Within $password $repo) -or (Within $state $source) -or (Within $state $repo) -or (Within $source $state) -or (Within $repo $state) -or (Within $password $state)) { throw 'File source, repository, password and scheduler state must be separately held.' }
    $canonical = @($source,$repo,$password,$lock.RESTIC_IMAGE) | ConvertTo-Json -Compress
    $hash = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($canonical))).ToLowerInvariant()
    @{ source=$source; repository=$repo; password=$password; image=$lock.RESTIC_IMAGE; state=$state; fingerprint=$hash; name='nuxt-layers-desktop-file-maintenance' }
}
function Get-DesktopFileMaintenanceState([hashtable]$Config,[string]$OperationsDirectory) {
    $marker = Join-Path $OperationsDirectory 'file-maintenance-owner.json'
    if (-not (Test-Path -LiteralPath $marker)) { return $null }
    try {
        $profile = Get-DesktopFileMaintenanceProfile $Config $OperationsDirectory
        $owner = Get-Content -LiteralPath $marker -Raw | ConvertFrom-Json -AsHashtable
        if ($owner.version -ne 1 -or $owner.fingerprint -cne $profile.fingerprint) { return 'configuration-mismatch' }
        $status = Get-Content -LiteralPath (Join-Path $profile.state 'status.json') -Raw | ConvertFrom-Json -AsHashtable
        $observed = [datetimeoffset]::Parse([string]$status.observedAt)
        if ($observed -lt [datetimeoffset]::UtcNow.AddMinutes(-30) -or $observed -gt [datetimeoffset]::UtcNow.AddMinutes(1)) { return 'unknown' }
        if ($status.state -notin @('backup-running','backup-completed-not-restore-verified','previous-backup-not-restore-verified','failed')) { return 'failed' }
        return [string]$status.state
    } catch { return 'unknown' }
}
