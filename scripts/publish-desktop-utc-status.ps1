#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param([switch]$Continuous)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'desktop-utc-state.ps1')
$root=Get-DesktopUtcRoot
$dir=Join-Path $root 'consumer'
Assert-DesktopUtcDirectory $root
Assert-DesktopUtcDirectory $dir
$target=Join-Path $dir 'status.json'
$schema=Join-Path $PSScriptRoot '../desktop/contracts/utc-assurance.schema.json'
do {
    $json=& (Join-Path $PSScriptRoot 'get-desktop-utc-status.ps1') | Out-String
    if (-not (Test-Json -Json $json -SchemaFile $schema)) {throw 'Invalid UTC assurance evidence; existing evidence expires without renewal.'}
    Assert-DesktopUtcDirectory $dir
    $temp=Join-Path $dir ([guid]::NewGuid().ToString()+'.tmp')
    try {
        [IO.File]::WriteAllText($temp,$json,[Text.UTF8Encoding]::new($false))
        $acl=Get-Acl -LiteralPath $temp
        $acl.SetOwner([Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))
        Set-Acl -LiteralPath $temp -AclObject $acl
        [IO.File]::Move($temp,$target,$true)
    } finally {if (Test-Path -LiteralPath $temp) {Remove-Item -LiteralPath $temp -Force}}
    if ($Continuous) {Start-Sleep -Seconds 3}
} while ($Continuous)
