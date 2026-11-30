#Requires -Version 7
[CmdletBinding()]
param([switch]$Continuous)
$ErrorActionPreference='Stop'
$dir=Join-Path $env:LOCALAPPDATA 'NuxtLayers/operations/utc/consumer'
New-Item -ItemType Directory -Force $dir | Out-Null
$target=Join-Path $dir 'status.json'
$schema=Join-Path $PSScriptRoot '../desktop/contracts/utc-assurance.schema.json'
do {
    $json=& (Join-Path $PSScriptRoot 'get-desktop-utc-status.ps1') | Out-String
    if (-not (Test-Json -Json $json -SchemaFile $schema)) {throw 'Invalid UTC assurance evidence; existing evidence expires without renewal.'}
    $temp=Join-Path $dir ([guid]::NewGuid().ToString()+'.tmp')
    try {
        [IO.File]::WriteAllText($temp,$json,[Text.UTF8Encoding]::new($false))
        [IO.File]::Move($temp,$target,$true)
    } finally {if (Test-Path -LiteralPath $temp) {Remove-Item -LiteralPath $temp -Force}}
    if ($Continuous) {Start-Sleep -Seconds 3}
} while ($Continuous)
