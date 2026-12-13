#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,
      [Parameter(Mandatory)][string]$SourceDirectory,
      [Parameter(Mandatory)][string]$RepositoryDirectory,
      [Parameter(Mandatory)][string]$PasswordFile,
      [ValidateSet('Initialise','Backup','Check','Restore')][string]$Operation='Backup',
      [string]$RestoreDirectory)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
Assert-DesktopRuntimeImage $lock.RESTIC_IMAGE 'RESTIC_IMAGE'
$source = (Resolve-Path -LiteralPath $SourceDirectory).Path
$repo = (Resolve-Path -LiteralPath $RepositoryDirectory).Path
$password = (Resolve-Path -LiteralPath $PasswordFile).Path
function Test-Within($Child,$Parent) {
    $Child.Equals($Parent,[StringComparison]::OrdinalIgnoreCase) -or $Child.StartsWith($Parent.TrimEnd('\')+'\',[StringComparison]::OrdinalIgnoreCase)
}
if ((Test-Within $repo $source) -or (Test-Within $source $repo) -or (Test-Within $password $source) -or (Test-Within $password $repo)) { throw 'Source, destination and recovery secret must be separately held.' }
if ([IO.Path]::GetPathRoot($source) -eq [IO.Path]::GetPathRoot($repo)) { Write-Warning 'Same-drive backup is not physical failure protection.' }
$common = @('run','--rm','--network','none','--memory','512m','--cpus','1','--pids-limit','128','-v',"${password}:/run/backup-password:ro")
switch ($Operation) {
    'Initialise' {
        if (@(Get-ChildItem -LiteralPath $repo -Force).Count) { throw 'Repository target must be empty for initialisation.' }
        docker @common -v "${repo}:/backup" $lock.RESTIC_IMAGE --password-file /run/backup-password -r /backup init
    }
    'Backup' {
        docker @common -v "${repo}:/backup" -v "${source}:/source:ro" $lock.RESTIC_IMAGE --password-file /run/backup-password -r /backup backup --tag desktop-files-v1 /source
        . (Join-Path $PSScriptRoot 'desktop-backup-retention.ps1')
        $retention=Get-ApprovedManualResticRetention (Join-Path $env:LOCALAPPDATA 'NuxtLayers/development') Files $repo $password $source
        if ($retention -and -not (Test-Path -LiteralPath (Join-Path $repo '.nuxt-layers-retention-hold'))) {
            docker @common -v "${repo}:/backup" $lock.RESTIC_IMAGE --password-file /run/backup-password -r /backup forget --tag desktop-files-v1 --group-by paths --keep-within "$($retention.days)d" --keep-last $retention.minimum --keep-tag protected --prune
        }
    }
    'Check' {
        docker @common -v "${repo}:/backup" $lock.RESTIC_IMAGE --password-file /run/backup-password -r /backup check --read-data
    }
    'Restore' {
        if (-not $RestoreDirectory) { throw 'Independent empty restore directory required.' }
        $target = (Resolve-Path -LiteralPath $RestoreDirectory).Path
        if ((Test-Within $target $source) -or (Test-Within $source $target) -or (Test-Within $target $repo) -or (Test-Within $repo $target) -or @(Get-ChildItem -LiteralPath $target -Force).Count) { throw 'Unsafe restore destination.' }
        docker @common -v "${repo}:/backup" -v "${target}:/restore" $lock.RESTIC_IMAGE --password-file /run/backup-password -r /backup restore latest --tag desktop-files-v1 --target /restore
    }
}
