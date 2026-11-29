#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock,
      [Parameter(Mandatory)][ValidateSet('MalwareScan','ImageMetadata','MediaMetadata','Ocr','DocumentPdf')][string]$Operation,
      [Parameter(Mandatory)][string]$InputFile,
      [Parameter(Mandatory)][string]$OutputDirectory,
      [string]$SignatureDirectory)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
$name = @{MalwareScan='CLAMAV_IMAGE';ImageMetadata='VIPS_IMAGE';MediaMetadata='FFMPEG_IMAGE';Ocr='TESSERACT_IMAGE';DocumentPdf='LIBREOFFICE_IMAGE'}[$Operation]
$image = $lock[$name]
if ($image -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') { throw "Reviewed processing image required: $name" }
$inputItem = Get-Item -LiteralPath $InputFile
$outputItem = Get-Item -LiteralPath $OutputDirectory
if ($inputItem.PSIsContainer -or $inputItem.Length -gt 268435456 -or ($inputItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Invalid processing input.' }
if (-not $outputItem.PSIsContainer -or ($outputItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or @(Get-ChildItem -LiteralPath $outputItem.FullName -Force).Count) { throw 'Independent empty output directory required.' }
$inputPath = $inputItem.FullName
$outputPath = $outputItem.FullName
$ext = $inputItem.Extension.ToLowerInvariant()
if ($ext -notmatch '^\.[a-z0-9]{1,10}$') { throw 'Unsupported file extension.' }
$mount = "/input/document$ext"
$argsList = @('run','--rm','--network','none','--read-only','--cap-drop','ALL','--security-opt','no-new-privileges','--user','65534:65534','--memory','1g','--cpus','2','--pids-limit','128','--tmpfs','/tmp:rw,nosuid,nodev,size=512m,mode=1777','-e','HOME=/tmp','-v',"${inputPath}:${mount}:ro",'-v',"${outputPath}:/output")
switch ($Operation) {
    'MalwareScan' {
        if (-not $SignatureDirectory) { throw 'Verified current offline signature directory required.' }
        $sig = (Resolve-Path -LiteralPath $SignatureDirectory).Path
        docker @argsList -v "${sig}:/signatures:ro" --entrypoint clamscan $image --database=/signatures --no-summary $mount
    }
    'ImageMetadata' { docker @argsList --entrypoint vipsheader $image -a $mount }
    'MediaMetadata' { docker @argsList --entrypoint ffprobe $image -v error -show_format -show_streams -of json $mount }
    'Ocr' { docker @argsList --entrypoint tesseract $image $mount /output/text -l eng }
    'DocumentPdf' { docker @argsList --entrypoint libreoffice $image -env:UserInstallation=file:///tmp/lo --headless --convert-to pdf --outdir /output $mount }
}
