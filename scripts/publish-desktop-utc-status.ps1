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
$private=Join-Path $root 'private'
Assert-DesktopUtcDirectory $private
$lock=[IO.File]::Open((Join-Path $private 'publisher.lock'),'OpenOrCreate','ReadWrite','None')
try {
$target=Join-Path $dir 'status.json'
$schema=Join-Path $PSScriptRoot '../desktop/contracts/utc-assurance.schema.json'
$heartbeat=[Diagnostics.Stopwatch]::StartNew()
$previousState=$null
if ($Continuous) {Write-Host "Continuous UTC publisher running at $target; press Ctrl+C to stop."}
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
    $status=$json | ConvertFrom-Json
    if (-not $Continuous -or $status.state -ne $previousState -or $heartbeat.Elapsed.TotalSeconds -ge 15) {
        Write-Host ("UTC published: {0}; state={1}; trusted={2}; source={3}" -f $status.observedAt,$status.state,$status.trusted,$status.witnessSource)
        $heartbeat.Restart()
        $previousState=$status.state
    }
    if ($Continuous) {Start-Sleep -Seconds 3}
} while ($Continuous)
} finally {$lock.Dispose()}
