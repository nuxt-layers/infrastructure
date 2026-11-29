#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([switch]$AcceptManagementAuthority,[switch]$AcceptManagementStorageMigration)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptManagementAuthority) { throw 'Explicit existing management authority required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$config=Get-Content -LiteralPath (Join-Path $base 'operations/maintenance.json') -Raw | ConvertFrom-Json -AsHashtable
if (-not $config.imageLock) { throw 'Existing development installation and image lock required.' }
# Existing token worker, PostgreSQL, Temporal, SeaweedFS, mail and ingress
# providers remain running. Only the management service images and ingress
# maintenance worker are provisioned by this upgrade.
& (Join-Path $PSScriptRoot 'start-desktop-ingress-maintenance.ps1')
& (Join-Path $PSScriptRoot 'start-desktop-management.ps1') -ImageLock $config.imageLock -AcceptManagementAuthority -AcceptManagementStorageMigration:$AcceptManagementStorageMigration
& (Join-Path $PSScriptRoot 'prepare-desktop-object-maintenance.ps1')
& (Join-Path $PSScriptRoot 'verify-desktop-support.ps1')
Write-Host 'Autonomous operations upgrade applied; run verify-desktop-autonomous-operations.ps1 for qualified acceptance.'
