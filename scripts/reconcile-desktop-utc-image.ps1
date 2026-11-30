#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'desktop-utc-state.ps1')
. (Join-Path $PSScriptRoot 'desktop-utc-image.ps1')
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') {throw 'Docker Desktop Linux engine required.'}
$root=Get-DesktopUtcRoot
$private=Join-Path $root 'private'
Assert-DesktopUtcDirectory $root
Assert-DesktopUtcDirectory $private
Assert-DesktopUtcDirectory (Join-Path $root 'consumer')
$path=Join-Path $private 'applied.json'
$record=Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
$policyPath=Join-Path $PSScriptRoot '../desktop/time/policy.json'
$policy=Get-Content -LiteralPath $policyPath -Raw | ConvertFrom-Json
if ($record.revision -cne $policy.revision -or $record.policyHash -cne (Get-FileHash -LiteralPath $policyPath).Hash -or -not (Test-Path (Join-Path $private 'rollback.json'))) {throw 'Applied policy or rollback evidence differs'}
$rows=(docker inspect nuxt-layers-utc-witness | Out-String) | ConvertFrom-Json -NoEnumerate
if ($rows.Count -ne 1) {throw 'Expected exactly one witness'}
$w=$rows[0]
if ($w.Config.Labels.'nuxt-layers.owner' -cne 'utc-witness' -or $w.Config.Labels.'nuxt-layers.policy' -cne $policy.revision -or
    -not $w.State.Running -or $w.HostConfig.Privileged -or -not $w.HostConfig.ReadonlyRootfs -or
    ('ALL' -notin $w.HostConfig.CapDrop -and 'CAP_ALL' -notin $w.HostConfig.CapDrop) -or
    @($w.HostConfig.CapAdd | Where-Object {$_}).Count -gt 0 -or
    @($w.HostConfig.PortBindings.PSObject.Properties | Where-Object {$_}).Count -gt 0 -or
    @($w.Mounts | Where-Object {$_.Type -ne 'tmpfs'}).Count -gt 0) {throw 'Witness isolation or policy differs'}
if (Confirm-DesktopUtcImageIdentity $record.imageId $w) {Write-Host 'PASS: recorded immutable identity already matches the running witness.';return}
if (-not (Confirm-DesktopUtcImageViaProbe $record.imageId $w)) {throw 'Immutable image equivalence not proven; record unchanged.'}
$after=(docker inspect $w.Id | Out-String) | ConvertFrom-Json -NoEnumerate
if ($after.Count -ne 1 -or -not $after[0].State.Running -or $after[0].ImageManifestDescriptor.Digest -cne $w.ImageManifestDescriptor.Digest) {throw 'Witness changed during observation'}
$original=$record.imageId
$backup=Join-Path $private ('applied-before-image-reconciliation-'+[guid]::NewGuid().ToString()+'.json')
Copy-Item -LiteralPath $path -Destination $backup
$record.imageId=$w.ImageManifestDescriptor.Digest
$record.imageReconciliation=[ordered]@{originalImageId=$original;runtimeImageId=$w.Image;verifiedManifest=$record.imageId;observedAt=[datetimeoffset]::UtcNow.ToString('o');method='immutable-reference-stopped-container-probe'}
$temp=Join-Path $private ('applied-'+[guid]::NewGuid().ToString()+'.tmp')
[IO.File]::WriteAllText($temp,($record | ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
[IO.File]::Move($temp,$path,$true)
Write-Host "PASS: same immutable platform manifest $($record.imageId); original evidence retained. Windows Time and the running witness were not modified."
