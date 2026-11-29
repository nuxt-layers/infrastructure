#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,
      [string]$JenaArchive,
      [Parameter(Mandatory)][string]$InputDirectory)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
if ($lock.JAVA_IMAGE -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$' -or $lock.JENA_SHA512 -notmatch '^[a-fA-F0-9]{128}$') { throw 'Reviewed Java image and Jena archive hash required.' }

$source = (Resolve-Path (Join-Path $PSScriptRoot '../desktop/ontology')).Path
$inputPath = (Resolve-Path -LiteralPath $InputDirectory).Path
foreach ($name in @('schema.ttl','data.ttl','shapes.ttl')) {
    $file = Get-Item -LiteralPath (Join-Path $inputPath $name)
    if ($file.PSIsContainer -or $file.Length -gt 4194304 -or ($file.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid ontology input.' }
}
if (-not $JenaArchive) {
    $record = Get-Content -LiteralPath (Join-Path $env:LOCALAPPDATA 'NuxtLayers/ontology/runtime.json') -Raw | ConvertFrom-Json
    if ($record.javaImage -ne $lock.JAVA_IMAGE -or $record.jenaSha512 -ne $lock.JENA_SHA512 -or $record.sourceSha256 -ne (Get-FileHash (Join-Path $source 'Reason.java') -Algorithm SHA256).Hash -or $record.imageId -notmatch '^sha256:[a-f0-9]{64} --read-only --cap-drop ALL --security-opt no-new-privileges --user 65534:65534 --memory 768m --cpus 1 --pids-limit 96 --tmpfs '/tmp:rw,nosuid,nodev,size=384m,mode=1777' -v "${archive}:/jena.tar.gz:ro" -v "${source}:/runtime:ro" -v "${inputPath}:/input:ro" --entrypoint /bin/sh $lock.JAVA_IMAGE -ec 'mkdir /tmp/jena; timeout 45s tar -xzf /jena.tar.gz -C /tmp/jena --strip-components=1; exec timeout 90s java -Xmx256m -Djava.io.tmpdir=/tmp -cp "/tmp/jena/lib/*" /runtime/Reason.java'
) { throw 'Prepared runtime differs from reviewed inputs; prepare again explicitly.' }
    docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges --user 65534:65534 --memory 768m --cpus 1 --pids-limit 96 --tmpfs '/tmp:rw,nosuid,nodev,size=384m,mode=1777' -v "${inputPath}:/input:ro" $record.imageId
    return
}
$archive = (Resolve-Path -LiteralPath $JenaArchive).Path
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA512).Hash -ne $lock.JENA_SHA512) { throw 'Jena archive integrity failure.' }
docker run --rm --network none --read-only --cap-drop ALL --security-opt no-new-privileges --user 65534:65534 --memory 768m --cpus 1 --pids-limit 96 --tmpfs '/tmp:rw,nosuid,nodev,size=384m,mode=1777' -v "${archive}:/jena.tar.gz:ro" -v "${source}:/runtime:ro" -v "${inputPath}:/input:ro" --entrypoint /bin/sh $lock.JAVA_IMAGE -ec 'mkdir /tmp/jena; timeout 45s tar -xzf /jena.tar.gz -C /tmp/jena --strip-components=1; exec timeout 90s java -Xmx256m -Djava.io.tmpdir=/tmp -cp "/tmp/jena/lib/*" /runtime/Reason.java'
