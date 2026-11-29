#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,[Parameter(Mandatory)][string]$JenaArchive)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
if ($lock.JAVA_IMAGE -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$' -or $lock.JENA_SHA512 -notmatch '^[a-fA-F0-9]{128}$') { throw 'Reviewed Java digest and Jena archive hash required.' }
$archive = (Resolve-Path -LiteralPath $JenaArchive).Path
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA512).Hash -ne $lock.JENA_SHA512) { throw 'Jena archive integrity failure.' }
$source = Join-Path $PSScriptRoot '../desktop/ontology'
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\ontology'
$null = New-Item -ItemType Directory -Force -Path $dir
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
icacls $dir /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
$context = Join-Path $dir ([guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $context
try {
    Copy-Item -LiteralPath $archive -Destination (Join-Path $context 'jena.tar.gz')
    Copy-Item -LiteralPath (Join-Path $source 'Dockerfile'),(Join-Path $source 'Reason.java') -Destination $context
    docker build --build-arg "JAVA_IMAGE=$($lock.JAVA_IMAGE)" --build-arg "JENA_SHA512=$($lock.JENA_SHA512.ToLowerInvariant())" -t nuxt-layers/desktop-ontology:local $context
    $id = (docker image inspect nuxt-layers/desktop-ontology:local --format '{{.Id}}' | Out-String).Trim()
    @{imageId=$id;javaImage=$lock.JAVA_IMAGE;jenaSha512=$lock.JENA_SHA512;sourceSha256=(Get-FileHash (Join-Path $source 'Reason.java') -Algorithm SHA256).Hash} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $dir 'runtime.json') -Encoding utf8
} finally { Remove-Item -LiteralPath $context -Recurse -Force }
