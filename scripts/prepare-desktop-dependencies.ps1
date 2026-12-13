#Requires -Version 7
[CmdletBinding()]
param([string]$Destination)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$source = Join-Path $root 'desktop/images.sources.json'
$reviewed = Get-Content -LiteralPath $source -Raw | ConvertFrom-Json -AsHashtable
# New source selections obtain a new immutable lock; never overwrite an older one.
$sourceHash=(Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()
if (-not $Destination) { $Destination=Join-Path $env:LOCALAPPDATA "NuxtLayers/dependencies/baseline-$sourceHash" }
$null = New-Item -ItemType Directory -Force -Path $Destination
$Destination = (Resolve-Path -LiteralPath $Destination).Path
if ((Get-Item -LiteralPath $Destination).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Dependency destination must not be a reparse point.' }
$archive = Join-Path $Destination 'apache-jena-6.3.0.tar.gz'
$lock = Join-Path $Destination 'images.lock.json'
$guard = [IO.File]::Open((Join-Path $Destination 'prepare.lock'),'OpenOrCreate','ReadWrite','None')
try {
    if (-not (Test-Path -LiteralPath $archive)) {
        $tmp = "$archive.partial"
        try {
            Invoke-WebRequest -Uri 'https://archive.apache.org/dist/jena/binaries/apache-jena-6.3.0.tar.gz' -OutFile $tmp
            if ((Get-FileHash -LiteralPath $tmp -Algorithm SHA512).Hash -ne $reviewed.JENA_SHA512) { throw 'Jena archive checksum mismatch.' }
            [IO.File]::Move($tmp,$archive)
        } finally { if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force } }
    }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA512).Hash -ne $reviewed.JENA_SHA512) { throw 'Existing Jena archive checksum mismatch; reconcile explicitly.' }
    if (-not (Test-Path -LiteralPath $lock)) {
        & (Join-Path $PSScriptRoot 'resolve-desktop-image-lock.ps1') -ReviewedSources $source -Destination $lock
    }
    $resolved = Get-Content -LiteralPath $lock -Raw | ConvertFrom-Json -AsHashtable
    foreach ($name in $reviewed.Keys) {
        if ($name -eq 'JENA_SHA512') { if ($resolved[$name] -ne $reviewed[$name]) { throw 'Existing Jena lock differs.' }; continue }
        if ($resolved[$name] -notmatch '@sha256:[a-f0-9]{64}$' -or ($resolved[$name] -split '@')[0] -cne $reviewed[$name]) { throw "Existing image lock differs: $name" }
    }
    [pscustomobject]@{ImageLock=$lock;JenaArchive=$archive;PgBackRestVersion='2.60.1-1.pgdg12+1'}
} finally { $guard.Dispose() }
