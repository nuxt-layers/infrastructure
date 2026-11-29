#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$BackupRoot,
      [Parameter(Mandatory)][ValidatePattern('^[0-9][0-9a-zA-Z.+:~-]*$')][string]$PgBackRestVersion,
      [Parameter(Mandatory)][switch]$ConfirmMaintenanceBaseline)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if (-not $ConfirmMaintenanceBaseline) { throw 'Verified recoverable baseline and stopped consumers required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
if (-not (Test-Path (Join-Path $dir 'development.env'))) { throw 'Initial development provisioning required.' }
$root = (Resolve-Path -LiteralPath $BackupRoot).Path
if ((Get-Item -LiteralPath $root).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Backup root must not be a junction or symbolic link.' }
if ($root -match '[\r\n\x27]') { throw 'Unsupported backup path characters.' }
if ([IO.Path]::GetPathRoot($root) -eq [IO.Path]::GetPathRoot($dir)) { Write-Warning 'Same-drive backup is not independent physical protection; also verify the Docker disk location.' }
$target = Join-Path $dir 'database-recovery.env'
if (Test-Path $target) { throw 'Recovery configuration already exists; reconcile without rotating secrets.' }
$guard = [IO.File]::Open((Join-Path $dir 'backup.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $app = Join-Path $root 'application'
    $temporal = Join-Path $root 'temporal'
    foreach ($path in @($app,$temporal)) {
        if (Test-Path $path) { throw 'Repository already exists; reconcile explicitly.' }
    }
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    foreach ($path in @($app,$temporal)) {
        New-Item -ItemType Directory -Path $path | Out-Null
        icacls $path /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    }
    function New-Secret { [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant() }
    @("PGBACKREST_VERSION='$PgBackRestVersion'","APP_BACKUP_DIR='$($app.Replace('\','/'))'","TEMPORAL_BACKUP_DIR='$($temporal.Replace('\','/'))'","APP_BACKUP_SECRET=$(New-Secret)","TEMPORAL_BACKUP_SECRET=$(New-Secret)") | Set-Content -LiteralPath $target -Encoding utf8
    Write-Host 'Recovery profile prepared. Independently escrow repository passwords before activation; verify backup bind permissions.'
} finally { $guard.Dispose() }
