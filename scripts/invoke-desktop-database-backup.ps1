#Requires -Version 7
[CmdletBinding()]
param([ValidateSet('Application','Temporal','Both')][string]$Scope='Both',
      [ValidateSet('Check','Full','Differential','Info')][string]$Operation='Full')
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
$guard = [IO.File]::Open((Join-Path $dir 'backup.lock'),'OpenOrCreate','ReadWrite','None')
try {
    $services = switch ($Scope) {
        'Application' { 'postgres-app' }
        'Temporal' { 'postgres-temporal' }
        'Both' { 'postgres-app'; 'postgres-temporal' }
    }
    foreach ($service in $services) {
        $ids = @(docker ps -q --filter 'label=com.docker.compose.project=nuxt-layers-development' --filter "label=com.docker.compose.service=$service")
        if ($ids.Count -ne 1) { throw "Exactly one running $service required." }
        $id = $ids[0]
        $mount = @(docker inspect --format '{{range .Mounts}}{{if eq .Destination "/backup"}}{{.Type}}{{end}}{{end}}' $id)
        if ($mount -ne 'bind') { throw "Independent backup bind mount required for $service." }
        docker exec -u postgres $id pgbackrest version | Out-Null
        switch ($Operation) {
            'Check' { docker exec -u postgres $id pgbackrest --stanza=desktop check }
            'Full' { docker exec -u postgres $id pgbackrest --stanza=desktop --type=full backup }
            'Differential' { docker exec -u postgres $id pgbackrest --stanza=desktop --type=diff backup }
            'Info' { docker exec -u postgres $id pgbackrest --stanza=desktop info }
        }
    }
} finally { $guard.Dispose() }
