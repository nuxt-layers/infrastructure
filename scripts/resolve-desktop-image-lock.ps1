#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ReviewedSources,
      [Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$input=Get-Content -LiteralPath $ReviewedSources -Raw | ConvertFrom-Json -AsHashtable
$names=@('COOLIFY_IMAGE','COOLIFY_POSTGRES_IMAGE','COOLIFY_REDIS_IMAGE','DOCKER_CLI_IMAGE','TRAEFIK_IMAGE','COREDNS_IMAGE','JAVA_IMAGE','RESTIC_IMAGE','TEMPORAL_ADMIN_IMAGE','AWS_CLI_IMAGE')
foreach ($optional in @('PGADMIN_IMAGE','VALKEY_ADMIN_IMAGE','TEMPORAL_UI_IMAGE','NODE_BUILD_IMAGE','GO_BUILD_IMAGE','MANAGEMENT_BASE_IMAGE','SEAWEFS_IMAGE','MAILPIT_IMAGE','TEMPORAL_SERVER_IMAGE','NGINX_IMAGE','MAINTENANCE_IMAGE','WIREMOCK_IMAGE','TOXIPROXY_IMAGE','CLAMAV_IMAGE','VIPS_IMAGE','FFMPEG_IMAGE','TESSERACT_IMAGE','LIBREOFFICE_IMAGE')) {
    if ($input[$optional]) { $names += $optional }
}
if ($input.JENA_SHA512 -notmatch '^[a-fA-F0-9]{128}$') { throw 'Independently reviewed Apache Jena SHA-512 required.' }
$result=[ordered]@{}
foreach ($name in $names) {
    $reference=[string]$input[$name]
    if ($reference -notmatch '^[a-zA-Z0-9./_-]+:[a-zA-Z0-9._-]+(?:@sha256:[a-f0-9]{64})?$' -or $reference -match ':latest(?:@|$)') { throw "Explicit reviewed version required: $name" }
    # This only resolves registry metadata. It does not pull or run an image.
    $description=docker buildx imagetools inspect $reference | Out-String
    $match=[regex]::Match($description,'(?m)^Digest:\s+(sha256:[a-f0-9]{64})\s*$')
    if (-not $match.Success) { throw "Cannot determine immutable manifest digest: $name" }
    $digest=$match.Groups[1].Value
    if ($reference -match '@' -and -not $reference.EndsWith("@$digest")) { throw "Digest mismatch: $name" }
    $result[$name]=($reference -split '@')[0]+'@'+$digest
}
$result.JENA_SHA512=$input.JENA_SHA512.ToLowerInvariant()
if (Test-Path -LiteralPath $Destination) { throw 'Destination already exists; do not overwrite a reviewed lock.' }
$result | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $Destination -Encoding utf8
Write-Host 'Immutable manifest references recorded. Compatibility, provenance, licences and platform availability remain owner review requirements.'
