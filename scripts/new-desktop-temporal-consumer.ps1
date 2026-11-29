#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]{1,29}[a-z0-9]$')][string]$Owner,
      [Parameter(Mandatory)][ValidateSet('Reader','Writer','Worker')][string]$Role)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
. (Join-Path $PSScriptRoot '../desktop/temporal/credentials.ps1')
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development\temporal-security'
if (-not (Test-Path (Join-Path $dir 'enabled'))) { throw 'Temporal authenticated transport is not configured.' }
$guard = [IO.File]::Open((Join-Path $dir 'consumers.lock'),'OpenOrCreate','ReadWrite','None')
try {
    if (Test-Path (Join-Path $dir 'rotation-pending.json')) { throw 'Temporal rotation incomplete; no credentials issued.' }
    $roleName = $Role.ToLowerInvariant()
    $namespace = "nl-$Owner"
    $consumer = "$Owner-$roleName"
    $target = Join-Path $dir "consumers/$consumer"
    if (Test-Path $target) { throw 'Existing consumer; reconcile or explicitly renew credentials.' }
    & (Join-Path $PSScriptRoot 'invoke-desktop-temporal-admin.ps1') -Namespace $namespace -Operation Ensure
    $null = New-Item -ItemType Directory -Path $target
    Copy-Item -LiteralPath (Join-Path $dir 'authority/ca.crt') -Destination (Join-Path $target 'ca.crt')
    New-DesktopTemporalLeaf (Join-Path $dir 'authority') $consumer $target 'client' $false $true
    $permissions = switch ($Role) {
        'Reader' { @("${namespace}:read") }
        'Writer' { @("${namespace}:write") }
        'Worker' { @("${namespace}:write","${namespace}:worker") }
    }
    Write-DesktopPrivateText (Join-Path $target 'token.jwt') (New-DesktopTemporalToken (Join-Path $dir 'authority') $consumer $permissions 60)
    $manifest = @{owner=$Owner;role=$Role;namespace=$namespace;address='127.0.0.1:7233';serverName='temporal';caFile='ca.crt';certificateFile='client.crt';keyFile='client.key';tokenFile='token.jwt'}
    $manifest | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $target 'connection.json') -Encoding utf8
    Write-Host "Scoped Temporal connection created: $consumer. Host must reload renewed tokens. Cross-namespace and role-denial acceptance required."
} finally { $guard.Dispose() }
