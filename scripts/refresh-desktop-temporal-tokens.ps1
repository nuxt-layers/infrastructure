#Requires -Version 7
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
if (@(docker ps -q --filter 'label=nuxt-layers.scope=desktop-temporal-maintenance').Count) { throw 'Docker-owned token maintenance is already running.' }
. (Join-Path $PSScriptRoot '../desktop/temporal/credentials.ps1')
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development\temporal-security'
if (-not (Test-Path (Join-Path $dir 'enabled'))) { return }
$guard = [IO.File]::Open((Join-Path $dir 'consumers.lock'),'OpenOrCreate','ReadWrite','None')
try {
    if (Test-Path (Join-Path $dir 'rotation-pending.json')) { throw 'Temporal rotation incomplete; no credentials issued.' }
    foreach ($folder in Get-ChildItem -LiteralPath (Join-Path $dir 'consumers') -Directory) {
        if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected consumer directory.' }
        $m = Get-Content -LiteralPath (Join-Path $folder.FullName 'connection.json') -Raw | ConvertFrom-Json
        if ($m.owner -notmatch '^[a-z][a-z0-9-]{1,29}[a-z0-9]$' -or $m.role -notin @('Reader','Writer','Worker') -or $m.namespace -cne "nl-$($m.owner)" -or $folder.Name -cne "$($m.owner)-$($m.role.ToLowerInvariant())") { throw 'Unexpected scoped consumer manifest.' }
        Assert-DesktopTemporalCertificate (Join-Path $folder.FullName 'client.crt')
        $namespace = $m.namespace
        $permissions = switch ($m.role) {
            'Reader' { @("${namespace}:read") }
            'Writer' { @("${namespace}:write") }
            'Worker' { @("${namespace}:write","${namespace}:worker") }
        }
        $path = Join-Path $folder.FullName 'token.jwt'
        Write-DesktopPrivateText "$path.next" (New-DesktopTemporalToken (Join-Path $dir 'authority') $folder.Name $permissions 60)
        [IO.File]::Move("$path.next",$path,$true)
    }
} finally { $guard.Dispose() }
