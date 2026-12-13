#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ImageLock,
    [Parameter(Mandatory)][string]$JenaArchive,
    [Parameter(Mandatory)][string]$ImageTag,
    [Parameter(Mandatory)][string]$ContextRoot,
    [string]$MetadataFile
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
Assert-DesktopInfrastructureEngine
$lock=Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
if ($lock.JAVA_IMAGE -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$' -or
    $lock.JENA_SHA512 -notmatch '^[a-fA-F0-9]{128}$') { throw 'Reviewed Java digest and Jena archive hash required.' }
if ($ImageTag -notmatch '^nuxt-layers/desktop-ontology:(local|clean-[a-f0-9]{40})$') { throw 'Unexpected ontology image tag.' }
$archive=(Resolve-Path -LiteralPath $JenaArchive).Path
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA512).Hash -ne $lock.JENA_SHA512) { throw 'Jena archive integrity failure.' }
$source=Join-Path $PSScriptRoot '../desktop/ontology'
$context=Join-Path (Resolve-Path -LiteralPath $ContextRoot).Path ([guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $context
try {
    Copy-Item -LiteralPath $archive -Destination (Join-Path $context 'jena.tar.gz')
    Copy-Item -LiteralPath (Join-Path $source 'Dockerfile'),(Join-Path $source 'Reason.java') -Destination $context
    $arguments=@('build','--build-arg',"JAVA_IMAGE=$($lock.JAVA_IMAGE)",'--build-arg',"JENA_SHA512=$($lock.JENA_SHA512.ToLowerInvariant())",'-t',$ImageTag)
    if ($MetadataFile) {
        $arguments+=@('--progress=plain','--no-cache','--sbom=true','--provenance=mode=min','--metadata-file',$MetadataFile)
    }
    docker @arguments $context | Out-Host
} finally { Remove-Item -LiteralPath $context -Recurse -Force }
