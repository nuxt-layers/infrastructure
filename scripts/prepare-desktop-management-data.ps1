#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,[switch]$AcceptManagementAuthority)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if (-not $AcceptManagementAuthority) { throw 'Explicit management authority required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
if ($lock.DOCKER_CLI_IMAGE -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') { throw 'Reviewed CLI image required.' }
# The daemon bind source must be the same absolute Linux path Coolify uses over SSH.
# Never mount the daemon root, Windows root, or native Debian filesystem.
$path = '/data/coolify'
$old = @(docker volume ls --filter 'label=com.docker.compose.project=nuxt-layers-management' --format '{{.Name}}')
foreach ($name in @('ssh','applications','databases','services','backups','images','management_data')) {
    $volume = "nuxt-layers-management_$name"
    if ($volume -in $old) {
        # Existing state is not migrated or overwritten automatically.
        $hasFiles = (docker run --rm --network none --read-only --mount "type=volume,src=$volume,dst=/old,readonly" --entrypoint sh $lock.DOCKER_CLI_IMAGE -ec 'if test -n "$(ls -A /old)"; then echo nonempty; fi' | Out-String).Trim()
        if ($hasFiles -eq 'nonempty') { throw "Existing Coolify volume $volume contains data. Preserve and explicitly reconcile before switching to daemon paths." }
    }
}
$script = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../desktop/management/prepare-data.sh') -Raw
$script = $script.Replace("`r`n","`n").Replace("`r","`n")
# Pass the normalized script as a single argument, not a Windows text pipeline.
docker run --rm --network none --read-only -v "${path}:/desktop-data" --entrypoint sh $lock.DOCKER_CLI_IMAGE -ec $script
# Independently mount the exact path as a deployment would; do not infer host path identity.
$observed = (docker run --rm --network none --read-only --mount "type=bind,src=$path/nuxt-layers-probe,dst=/probe,readonly" --entrypoint sh $lock.DOCKER_CLI_IMAGE -ec 'cat /probe/index.html' | Out-String).Trim()
if ($observed -cne 'nuxt-layers-desktop-bind-probe-v1') { throw 'Daemon path is not visible to an independent container.' }
