#Requires -Version 7
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\support'
$ca = Join-Path $dir 'authority/ca.crt'
if (-not (Test-Path $ca)) { throw 'Provision the local ingress CA first.' }
$registry=Get-Content -LiteralPath (Join-Path $dir 'routes.json') -Raw | ConvertFrom-Json
$operatorHosts=@($registry.operatorRoutes.hostname | Where-Object { $_ })
node (Join-Path $PSScriptRoot '../desktop/support/verify.mjs') $ca @operatorHosts
if (Test-Path -LiteralPath (Join-Path $dir 'administration/profile.json')) { & (Join-Path $PSScriptRoot 'verify-desktop-administration.ps1') }
