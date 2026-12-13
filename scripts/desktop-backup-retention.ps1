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
