#Requires -Version 7
[CmdletBinding()]
param(
    [ValidateSet('Provider','Maintenance','Autonomous','Certificates','Capture','VerifyStopped','VerifyRestarted','UTC','Full')][string]$Scope='Provider',
    [switch]$AcceptVerification,
    [switch]$RestoreDrill,
    [switch]$CheckFileRepository,
    [switch]$CheckObjectRepository,
    [switch]$RequireComplete
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptVerification) { throw 'Explicit authorisation required for acceptance checks.' }
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if ($Scope -in @('Certificates','Capture','VerifyStopped','VerifyRestarted')) {
    & (Join-Path $PSScriptRoot 'verify-desktop-development-readiness.ps1') -Operation $Scope
    return
}
Assert-DesktopInfrastructureEngine
if ($Scope -eq 'UTC') { & (Join-Path $PSScriptRoot 'verify-desktop-utc.ps1') -WaitSeconds 600; return }
if ($Scope -eq 'Maintenance') { & (Join-Path $PSScriptRoot 'verify-desktop-maintenance.ps1') -RequireComplete:$RequireComplete; return }
if ($Scope -eq 'Autonomous') { & (Join-Path $PSScriptRoot 'verify-desktop-autonomous-operations.ps1') -RequireComplete:$RequireComplete; return }
if ($Scope -eq 'Full') {
    & (Join-Path $PSScriptRoot 'verify-desktop-stack.ps1') -RestoreDrill:$RestoreDrill -CheckFileRepository:$CheckFileRepository -CheckObjectRepository:$CheckObjectRepository -ReportOutstanding:(-not $RequireComplete)
    return
}
& (Join-Path $PSScriptRoot 'verify-infrastructure-catalogue.ps1')
& (Join-Path $PSScriptRoot 'verify-development.ps1')
& (Join-Path $PSScriptRoot 'verify-desktop-support.ps1')
$ids=@(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-development' --filter 'label=com.docker.compose.service=postgres-app')
if ($ids.Count -ne 1) { throw 'Exactly one application database required.' }
$id=$ids[0]
Get-Content -Raw -LiteralPath (Join-Path $root 'postgres/verify-search.sql') | docker exec -i -u postgres $id psql -X -U nuxt_bootstrap -d nuxt_layers -v ON_ERROR_STOP=1
$extensions=(docker exec -u postgres $id psql -X -At -U nuxt_bootstrap -d nuxt_layers -v ON_ERROR_STOP=1 -c "SELECT count(*) FROM pg_extension WHERE extname='age' OR (extname='pgmq' AND extversion='1.13.2')" | Out-String).Trim()
$cron=(docker exec -u postgres $id psql -X -At -U nuxt_bootstrap -d postgres -v ON_ERROR_STOP=1 -c "SELECT count(*) FROM pg_extension WHERE extname='pg_cron'" | Out-String).Trim()
if ($extensions -ne '2' -or $cron -ne '1') { throw 'AGE, PGMQ or maintenance extension presence failed.' }
node (Join-Path $PSScriptRoot 'verify-node-icu.mjs')
& (Join-Path $PSScriptRoot 'invoke-desktop-temporal-admin.ps1') -Namespace default -Operation Describe
& (Join-Path $PSScriptRoot 'invoke-desktop-database-backup.ps1') -Operation Check
Write-Host 'PASS: selected provider, search, Node ICU, authenticated Temporal namespace and archive probes. Owner-specific functionality, isolation, recovery and installation acceptance remain independent.'
