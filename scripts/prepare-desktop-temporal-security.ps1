#Requires -Version 7
param([Parameter(Mandatory)][switch]$ConfirmMaintenance)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if (-not $ConfirmMaintenance) { throw 'Stop consumers before changing Temporal transport.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers/development'
if (-not (Test-Path (Join-Path $dir 'development.env'))) { throw 'Provision development first.' }
$target = Join-Path $dir 'temporal-security'
$envFile = Join-Path $dir 'temporal-security.env'
if ((Test-Path $target) -or (Test-Path $envFile)) { throw 'Existing security state; reconcile without replacing keys.' }
New-Item -ItemType Directory -Path $target | Out-Null
$sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
icacls $target /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
& (Join-Path $PSScriptRoot 'new-temporal-h2-certificates.ps1') -Directory $target -ValidityDays 180
$rsa = [Security.Cryptography.RSA]::Create(3072)
try {
    [IO.File]::WriteAllText((Join-Path $target 'client/jwt.key'),$rsa.ExportPkcs8PrivateKeyPem())
    $p = $rsa.ExportParameters($false)
    function Encode([byte[]]$Bytes) { [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+','-').Replace('/','_') }
    @{keys=@(@{kty='RSA';kid='desktop';alg='RS256';use='sig';n=(Encode $p.Modulus);e=(Encode $p.Exponent)})} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $target 'public/jwks.json') -Encoding utf8
} finally { $rsa.Dispose() }
@("DESKTOP_TEMPORAL_PUBLIC_DIR='$((Join-Path $target 'public').Replace('\','/'))'","DESKTOP_TEMPORAL_SERVER_DIR='$((Join-Path $target 'server').Replace('\','/'))'") | Set-Content -LiteralPath $envFile -Encoding utf8
Write-Host 'Temporal TLS and signing material prepared. Signing key is operator-only. Activate during maintenance.'
