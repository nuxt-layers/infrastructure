#Requires -Version 7
# Parse tracked PowerShell source before the expensive dependency preparation.
# No script is invoked, no container started and no installation state altered.
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$files=@(git -C $root ls-files -- '*.ps1')
if (-not $files.Count) { throw 'No tracked PowerShell scripts found.' }
$failures=@(foreach ($file in $files) {
    $tokens=$null
    $errors=$null
    $null=[System.Management.Automation.Language.Parser]::ParseFile((Join-Path $root $file),[ref]$tokens,[ref]$errors)
    foreach ($errorItem in $errors) { "${file}:$($errorItem.Extent.StartLineNumber): $($errorItem.Message)" }
})
if ($failures.Count) { throw ("Infrastructure PowerShell syntax errors:" + [Environment]::NewLine + ($failures -join [Environment]::NewLine)) }
& (Join-Path $PSScriptRoot 'verify-infrastructure-catalogue.ps1')
Write-Host 'PASS: tracked PowerShell syntax and infrastructure contract references. No image preparation or provider execution performed.'
