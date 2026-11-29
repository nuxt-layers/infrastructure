#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9_]{0,30}$')][string]$Owner)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
if (-not (Test-Path (Join-Path $dir 'development.env'))) { throw 'Provision development first.' }
$owners = Join-Path $dir 'owners'
$null = New-Item -ItemType Directory -Force -Path $owners
$guard = [IO.File]::Open((Join-Path $owners 'provision.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $target = Join-Path $owners $Owner
    if (Test-Path $target) { throw 'Owner configuration exists; reconcile explicitly, do not rotate automatically.' }
    $ids = @(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-development' --filter 'label=com.docker.compose.service=postgres-app')
    if ($ids.Count -ne 1) { throw 'Exactly one running application database required.' }
    $id = $ids[0]
    $roles = @{migration="nl_${Owner}_migration";runtime="nl_${Owner}_runtime";diagnostic="nl_${Owner}_diagnostic"}
    $null = New-Item -ItemType Directory -Path $target
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    icacls $target /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    $credentials = @{}
    foreach ($kind in $roles.Keys) {
        $password = [Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
        $credentials[$kind] = $password
        @{schema=$Owner;host='127.0.0.1';port=5432;database='nuxt_layers';user=$roles[$kind];password=$password} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $target "$kind.json") -Encoding utf8
    }
    # Existing template creates NOLOGIN roles and a dedicated schema; grants remain owner migration responsibility.
    Get-Content -Raw (Join-Path $root 'postgres/provision/owner.sql') | docker exec -i $id psql -X -q -U nuxt_bootstrap -d nuxt_layers -v ON_ERROR_STOP=1 -v "owner_schema=$Owner" -v "migration_role=$($roles.migration)" -v "runtime_role=$($roles.runtime)" -v "diagnostic_role=$($roles.diagnostic)" | Out-Null
    # Pass generated hex-only secrets through stdin, never as process arguments.
    $sql = @('BEGIN;', "SET LOCAL password_encryption = 'scram-sha-256';")
    foreach ($kind in $roles.Keys) {
        $sql += "ALTER ROLE $($roles[$kind]) LOGIN PASSWORD '$($credentials[$kind])';"
        $sql += "ALTER ROLE $($roles[$kind]) IN DATABASE nuxt_layers SET search_path TO $Owner, pg_catalog;"
    }
    $sql += 'COMMIT;'
    ($sql -join "`n") | docker exec -i $id psql -X -q -U nuxt_bootstrap -d nuxt_layers -v ON_ERROR_STOP=1 | Out-Null
    # Verify actual role shape, not just successful CREATE acknowledgement.
    $query = "SELECT count(*) FROM pg_roles WHERE rolname IN ('$($roles.migration)','$($roles.runtime)','$($roles.diagnostic)') AND rolcanlogin AND NOT rolsuper AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication AND NOT rolbypassrls AND NOT rolinherit"
    if ((docker exec $id psql -X -At -U nuxt_bootstrap -d nuxt_layers -c $query | Out-String).Trim() -ne '3') { throw 'Unexpected scoped role attributes.' }
    New-Item -ItemType File -Path (Join-Path $target 'roles-created') | Out-Null
    Write-Host "Scoped roles created for $Owner. Credentials saved separately under $target. Owner migrations and negative permission acceptance are required before use."
} finally { $guard.Dispose() }
