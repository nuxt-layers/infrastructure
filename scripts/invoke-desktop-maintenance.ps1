#Requires -Version 7
param([Parameter(Mandatory)][string]$Configuration)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$config = Get-Content -LiteralPath $Configuration -Raw | ConvertFrom-Json
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$guard = [IO.File]::Open((Join-Path $dir 'maintenance.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $status = & (Join-Path $PSScriptRoot 'get-desktop-status.ps1') | ConvertFrom-Json
    $status | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $dir 'last-status.json') -Encoding utf8
    if (@($status | Where-Object state -in @('missing','unknown','unavailable','degraded')).Count) { throw 'Core container availability degraded.' }
    foreach ($job in $config.fileBackups) {
        & (Join-Path $PSScriptRoot 'invoke-desktop-file-backup.ps1') -ImageLock $config.imageLock -SourceDirectory $job.source -RepositoryDirectory $job.repository -PasswordFile $job.passwordFile -Operation Backup
    }
    [datetime]::UtcNow.ToString('o') | Set-Content -LiteralPath (Join-Path $dir 'last-maintenance-success') -Encoding utf8
} finally { $guard.Dispose() }
