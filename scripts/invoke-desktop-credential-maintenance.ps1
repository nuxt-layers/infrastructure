#Requires -Version 7
$ErrorActionPreference='Stop'
$failed=$false
try { & (Join-Path $PSScriptRoot 'refresh-desktop-temporal-tokens.ps1') } catch { $failed=$true }
try { & (Join-Path $PSScriptRoot 'resume-desktop-object-service.ps1') } catch { $failed=$true }
if ($failed) { throw 'Desktop credential/restart maintenance failed; inspect protected configuration and task history.' }
