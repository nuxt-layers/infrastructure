# Dot-source only. Existing installations have no automatic retention profile.
function Get-DesktopBackupRetention([string]$ConfigDirectory) {
    $path=Join-Path $ConfigDirectory 'backrest/retention.json'
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or ((Get-Item -LiteralPath $path -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe backup retention profile.' }
    $p=Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
    if ($p.schemaVersion -ne 1 -or $p.Count -ne 7) { throw 'Unsupported backup retention profile.' }
    foreach ($key in @('applicationDays','temporalDays','objectDays','fileDays')) {
        if ($p[$key] -isnot [long] -and $p[$key] -isnot [int]) { throw "Invalid retention period: $key" }
        if ($p[$key] -lt 1 -or $p[$key] -gt 3650) { throw "Invalid retention period: $key" }
    }
    foreach ($key in @('minimumFullBackups','minimumSnapshots')) {
        if (($p[$key] -isnot [long] -and $p[$key] -isnot [int]) -or $p[$key] -lt 2 -or $p[$key] -gt 100) { throw "Invalid retention minimum: $key" }
    }
    return $p
}
function Get-DesktopResticRetention([string]$ConfigDirectory,[ValidateSet('Files','Objects')][string]$Scope) {
    $p=Get-DesktopBackupRetention $ConfigDirectory
    if (-not $p) { return $null }
    $days=if ($Scope -eq 'Files') {$p.fileDays} else {$p.objectDays}
    return @{days=$days;minimum=$p.minimumSnapshots}
}

# Manual expiry is restricted to the exact approved maintenance repository.
function Get-ApprovedManualResticRetention([string]$ConfigDirectory,[ValidateSet('Files','Objects')][string]$Scope,[string]$Repository,[string]$Password,[string]$Source) {
    $policy=Get-DesktopResticRetention $ConfigDirectory $Scope
    if (-not $policy) { return $null }
    $configPath=Join-Path (Split-Path -Parent $ConfigDirectory) 'operations/maintenance.json'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) { return $null }
    $config=Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -AsHashtable
    $profile=if ($Scope -eq 'Files') { $config.fileBackup } else { $config.objectBackup }
    if (-not $profile) { return $null }
    if ($Repository -ne (Resolve-Path -LiteralPath $profile.repositoryDirectory).Path -or $Password -ne (Resolve-Path -LiteralPath $profile.passwordFile).Path) { return $null }
    if ($Scope -eq 'Files' -and $Source -ne (Resolve-Path -LiteralPath $profile.sourceDirectory).Path) { return $null }
    return $policy
}
