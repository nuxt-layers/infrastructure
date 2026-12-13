#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ConfigDirectory,[switch]$Authenticated)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ((docker context show).Trim() -ne 'desktop-linux') { throw 'Docker Desktop Linux context required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$compose = @('compose','--project-name','nuxt-layers-development','--env-file',(Join-Path $ConfigDirectory 'development.env'),'-f',(Join-Path $root 'hosting/compose.local.yaml'))
. (Join-Path $PSScriptRoot 'desktop-backup-repositories.ps1')
Assert-NoLegacyDesktopProfile $ConfigDirectory
if (Test-Path (Join-Path $ConfigDirectory 'backrest/enabled')) { $compose += @(Get-DesktopBackupOverlay $ConfigDirectory $root) }
if ($Authenticated) { $compose += @('-f',(Join-Path $root 'desktop/compose.temporal-security.yaml')) }
. (Join-Path $PSScriptRoot 'desktop-temporal-profile.ps1')
$current=Get-DesktopTemporalProfile $ConfigDirectory
$compose+=@(Get-DesktopCurrentTemporalOverlay $ConfigDirectory $root)
$executionSchema=if($current){$current.executionSchema}else{'1.16'}
$visibilitySchema=if($current){$current.visibilitySchema}else{'1.9'}
function Sql([string]$Database,[string]$Query) {
    (& docker @compose exec -T postgres-temporal psql -X -At -v ON_ERROR_STOP=1 -U temporal_bootstrap -d $Database -c $Query | Out-String).Trim()
}
$lock = [IO.File]::Open((Join-Path $ConfigDirectory 'initialise.lock'), 'OpenOrCreate', 'ReadWrite', 'None')
try {
    $marker = Join-Path $ConfigDirectory 'state/temporal-ready'
    $migration = Sql postgres "SELECT rolcanlogin FROM pg_roles WHERE rolname='temporal_migration'"
    $execution = Sql temporal "SELECT to_regclass('public.schema_version') IS NOT NULL"
    $visibility = Sql temporal_visibility "SELECT to_regclass('public.schema_version') IS NOT NULL"
    if ($migration -eq 't' -and $execution -eq 'f' -and $visibility -eq 'f' -and -not (Test-Path $marker)) {
        foreach ($target in @('temporal','temporal_visibility')) {
            $schema = if ($target -eq 'temporal') { 'temporal' } else { 'visibility' }
            if ($current) {
                $admin=Get-Content -Raw -LiteralPath (Join-Path $ConfigDirectory 'temporal-security/admin-image')
                if ($admin -notmatch '^temporalio/admin-tools:1\.32\.3@sha256:[a-f0-9]{64}$') { throw 'Matching current schema tool required.' }
                docker pull $admin | Out-Null
                # Migration password crosses stdin only; no CLI argument or Docker environment.
                & docker @compose exec -T postgres-temporal printenv H1_MIGRATION | docker run --rm -i --pull never --network nuxt-layers-development_persistence --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges --entrypoint /bin/sh $admin -ec 'IFS= read -r SQL_PASSWORD; test -n "$SQL_PASSWORD"; export SQL_PASSWORD; temporal-sql-tool --plugin postgres12 --ep postgres-temporal -p 5432 -u temporal_migration --db "$1" setup-schema -v 0.0; temporal-sql-tool --plugin postgres12 --ep postgres-temporal -p 5432 -u temporal_migration --db "$1" update-schema -d "/etc/temporal/schema/postgresql/v12/$2/versioned"' sh $target $schema
            } else {
            & docker @compose exec -T postgres-temporal printenv H1_MIGRATION | & docker @compose exec -T temporal bash -ec 'IFS= read -r SQL_PASSWORD; test -n "$SQL_PASSWORD"; export SQL_PASSWORD; temporal-sql-tool --plugin postgres12 --ep postgres-temporal -p 5432 -u temporal_migration --db "$1" setup-schema -v 0.0; temporal-sql-tool --plugin postgres12 --ep postgres-temporal -p 5432 -u temporal_migration --db "$1" update-schema -d "/etc/temporal/schema/postgresql/v12/$2/versioned"' bash $target $schema
            }
        }
        Get-Content -Raw (Join-Path $root 'temporal/hardened/finalise.sql') | & docker @compose exec -T postgres-temporal psql -X -U temporal_bootstrap -d postgres -v ON_ERROR_STOP=1
    } elseif ($migration -ne 'f' -or $execution -ne 't' -or $visibility -ne 't') {
        throw 'Unexpected or partially migrated state. Preserve data and reconcile explicitly.'
    }
    if ((Sql temporal 'SELECT curr_version FROM schema_version') -ne $executionSchema -or (Sql temporal_visibility 'SELECT curr_version FROM schema_version') -ne $visibilitySchema -or (Sql postgres "SELECT NOT rolcanlogin FROM pg_roles WHERE rolname='temporal_migration'") -ne 't' -or (Sql temporal "SELECT NOT has_table_privilege('temporal_execution','schema_version','UPDATE')") -ne 't' -or (Sql temporal_visibility "SELECT NOT has_table_privilege('temporal_visibility_runtime','schema_version','UPDATE')") -ne 't') { throw 'Temporal schema/role verification failed.' }
    if (-not (Test-Path $marker)) { New-Item -ItemType File -Path $marker | Out-Null }
    if ($Authenticated) { Write-Host 'Temporal schema and migration role verified; authenticated namespace bootstrap is separate.'; return }
    $ready = $false
    for ($attempt=0; $attempt -lt 30; $attempt++) {
        try {
            & docker @compose exec -T temporal tctl --address temporal:7233 namespace describe default 2>$null | Out-Null
            $ready = $true
            break
        } catch {
            try {
                & docker @compose exec -T temporal tctl --address temporal:7233 namespace register --rd 1 --namespace default 2>$null | Out-Null
            } catch { }
            Start-Sleep -Seconds 2
        }
    }
    if (-not $ready) { throw 'Temporal default namespace not ready; retain data and investigate.' }
    Write-Host 'PASS: Temporal schema, migration role and default namespace.'
} finally { $lock.Dispose() }
