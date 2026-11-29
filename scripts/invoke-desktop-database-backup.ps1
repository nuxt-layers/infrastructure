#Requires -Version 7
[CmdletBinding()]
param([ValidateSet('Backup','Check','Info','Full','Differential')][string]$Operation='Backup',
      [ValidateSet('Application','Temporal','Both')][string]$Scope='Both',
      [ValidateSet('full','diff','incr')][string]$Type='full')
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
if (-not (Test-Path (Join-Path $dir 'backrest/enabled'))) { throw 'Database backup is not enabled.' }
. (Join-Path $PSScriptRoot 'desktop-backup-repositories.ps1')
Assert-NoLegacyDesktopProfile $dir
$guard = [IO.File]::Open((Join-Path $dir 'backrest.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $repositories = Get-DesktopBackupRepositories $dir
    $services = switch ($Scope) {
        'Application' { 'postgres-app' }
        'Temporal' { 'postgres-temporal' }
        'Both' { 'postgres-app'; 'postgres-temporal' }
    }
    if ($Operation -eq 'Full') { $Operation = 'Backup'; $Type = 'full' }
    if ($Operation -eq 'Differential') { $Operation = 'Backup'; $Type = 'diff' }
    foreach ($service in $services) {
        $ids = @(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-development' --filter "label=com.docker.compose.service=$service")
        if ($ids.Count -ne 1) { throw "Exactly one running database required: $service" }
        $id = $ids[0]
        $mount = @(docker inspect --format '{{range .Mounts}}{{if eq .Destination "/backup"}}{{json .}}{{end}}{{end}}' $id | ConvertFrom-Json)
        if ($mount.Count -ne 1 -or -not $mount[0].RW -or ($repositories -and $mount[0].Type -ne 'bind') -or (-not $repositories -and $mount[0].Type -ne 'volume')) { throw "Unexpected repository mount: $service" }
        switch ($Operation) {
            'Backup' {
                docker exec -u postgres $id backrest check
                docker exec -u postgres $id backrest "--type=$Type" backup
            }
            'Check' { docker exec -u postgres $id backrest check }
            'Info' { docker exec -u postgres $id backrest --output=json info }
        }
    }
} finally { $guard.Dispose() }
