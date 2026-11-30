#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
# Never use user-supplied executable, module, context or plugin search paths in this elevated task.
$systemRoot=[Environment]::GetFolderPath('Windows')
$env:Path=(@($PSHOME,(Join-Path $systemRoot 'System32'),$systemRoot) -join ';')
$env:PSModulePath=(@((Join-Path $PSHOME 'Modules'),(Join-Path $systemRoot 'System32/WindowsPowerShell/v1.0/Modules')) -join ';')
foreach ($key in @('DOCKER_HOST','DOCKER_CONTEXT','DOCKER_CONFIG','DOCKER_CLI_PLUGIN_EXTRA_DIRS','DOCKER_TLS_VERIFY','DOCKER_CERT_PATH')) {Remove-Item "Env:$key" -ErrorAction SilentlyContinue}
. (Join-Path $PSScriptRoot 'desktop-utc-state.ps1')
$root=Get-DesktopUtcRoot
$private=Join-Path $root 'private'
$runtime=Join-Path $private 'publisher'
Assert-DesktopUtcDirectory $root
Assert-DesktopUtcDirectory $private
Assert-DesktopUtcDirectory $runtime
. (Join-Path $PSScriptRoot 'desktop-utc-executables.ps1')
$executables=Get-Content -LiteralPath (Join-Path $runtime 'executables.json') -Raw | ConvertFrom-Json
$pwsh=Assert-DesktopUtcExecutable $executables.pwsh 'pwsh.exe'
$docker=Assert-DesktopUtcExecutable $executables.docker 'docker.exe'
$env:Path=(@($PSHOME,(Split-Path -Parent $docker),(Join-Path $systemRoot 'System32'),$systemRoot) -join ';')
$env:DOCKER_CONFIG=Join-Path $runtime 'docker-config'
Assert-DesktopUtcDirectory $env:DOCKER_CONFIG
if (-not (Test-Path (Join-Path $private 'applied.json'))) {throw 'UTC policy is not applied.'}
$publisher=Join-Path $PSScriptRoot 'publish-desktop-utc-status.ps1'
while (Test-Path (Join-Path $private 'applied.json')) {
    # Separate process bounds Docker and Windows commands even while Desktop is stopped.
    $info=[Diagnostics.ProcessStartInfo]::new()
    $info.FileName=$pwsh
    foreach ($arg in @('-NoLogo','-NoProfile','-NonInteractive','-File',$publisher)) {$info.ArgumentList.Add($arg)}
    $info.WorkingDirectory=$runtime
    $info.UseShellExecute=$false
    $info.CreateNoWindow=$true
    $process=[Diagnostics.Process]::Start($info)
    try {
        if (-not $process.WaitForExit(12000)) {
            $process.Kill($true)
            # Existing evidence expires; never extend it on timeout.
        }
    } finally {
        if (-not $process.HasExited) {$process.Kill($true)}
        $process.Dispose()
    }
    Start-Sleep -Seconds 3
}
