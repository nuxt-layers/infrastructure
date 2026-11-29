#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,
      [switch]$AcceptLocalResidualRisk,[switch]$AcceptManagementAuthority,[switch]$ActivateDatabaseRecovery,[switch]$ActivateTemporalSecurity)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if (-not $AcceptLocalResidualRisk -or -not $AcceptManagementAuthority) { throw 'Both explicit local risk acknowledgements are required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$lockPath = (Resolve-Path -LiteralPath $ImageLock).Path
$lock = Get-Content -LiteralPath $lockPath -Raw | ConvertFrom-Json -AsHashtable
foreach ($name in @('COOLIFY_IMAGE','COOLIFY_POSTGRES_IMAGE','COOLIFY_REDIS_IMAGE','DOCKER_CLI_IMAGE','TRAEFIK_IMAGE','COREDNS_IMAGE','JAVA_IMAGE','RESTIC_IMAGE')) {
    if ($lock[$name] -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') { throw "Reviewed image required: $name" }
}
& (Join-Path $PSScriptRoot 'start-development.ps1') -AcceptLocalResidualRisk -ActivateDatabaseRecovery:$ActivateDatabaseRecovery -ActivateTemporalSecurity:$ActivateTemporalSecurity
& (Join-Path $PSScriptRoot 'start-desktop-management.ps1') -ImageLock $lockPath -AcceptManagementAuthority
& (Join-Path $PSScriptRoot 'start-desktop-support.ps1') -ImageLock $lockPath
& (Join-Path $PSScriptRoot 'get-desktop-status.ps1')
Write-Host 'Persistent service startup requested. Separate protocol and consumer acceptance required.'
