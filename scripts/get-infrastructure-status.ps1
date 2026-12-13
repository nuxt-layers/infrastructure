#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
Assert-DesktopInfrastructureEngine
$base=Get-DesktopInfrastructureRoot
$inventory=(& (Join-Path $PSScriptRoot 'update-infrastructure.ps1') -Stage Inventory | Out-String) | ConvertFrom-Json -AsHashtable
$services=@((& (Join-Path $PSScriptRoot 'get-desktop-status.ps1') | Out-String) | ConvertFrom-Json)
$installed=Test-Path -LiteralPath (Join-Path $base 'operations/installation.json')
$configuration=Test-Path -LiteralPath (Join-Path $base 'operations/maintenance.json')
$utc='unknown'
try {
    $e=(& (Join-Path $PSScriptRoot 'get-desktop-utc-status.ps1') | Out-String) | ConvertFrom-Json
    if ($e.trusted -eq $true -and $e.validUntil -and [datetimeoffset]::Parse([string]$e.validUntil) -gt [datetimeoffset]::UtcNow) { $utc='trusted-observation' }
    elseif ($e.state) { $utc=[string]$e.state }
} catch {}
$backup=@{databaseRepositoryConfigured=$false;independentKeyCopyConfigured=$false;fileConfigured=$false;objectConfigured=$false}
$backup.databaseRepositoryConfigured=Test-Path -LiteralPath (Join-Path $base 'development/backrest/repositories.env')
$backup.independentKeyCopyConfigured=Test-Path -LiteralPath (Join-Path $base 'development/backrest/recovery-key-directory')
if ($configuration) {
    try {
        $config=Get-DesktopMaintenanceConfiguration
        $backup.fileConfigured=[bool]$config.fileBackup
        $backup.objectConfigured=[bool]$config.objectBackup
    } catch {}
}
. (Join-Path $PSScriptRoot 'desktop-backup-retention.ps1')
$backup.retentionPolicy=Get-DesktopBackupRetention (Join-Path $base 'development')
$state='unverified'
if (-not @($inventory.containers | Where-Object { $_.project -in (Get-DesktopLifecycleProjects) }).Count) { $state='not-provisioned' }
elseif ($inventory.upgradePending -or @($services | Where-Object state -in @('missing','unavailable','degraded','unknown')).Count) { $state='degraded-or-incomplete' }
[ordered]@{
    schemaVersion=1;environment='docker-desktop-development';observedAt=[datetimeoffset]::UtcNow.ToString('o')
    state=$state;freshInstallationRecord=$installed;maintenanceConfigured=$configuration
    inventory=$inventory;expectedServices=$services;backupConfiguration=$backup;utc=$utc
    qualification='Read-only observation. Configured, running and container-healthy do not establish functional, recovery or installation acceptance.'
} | ConvertTo-Json -Depth 12
