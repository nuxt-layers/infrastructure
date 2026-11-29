#Requires -Version 7
param([Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]{0,30}$')][string]$Namespace)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$root = Join-Path $env:LOCALAPPDATA 'NuxtLayers/development/temporal-security/client'
function Encode([byte[]]$Bytes) { [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+','-').Replace('/','_') }
$rsa = [Security.Cryptography.RSA]::Create()
try {
    $rsa.ImportFromPem([IO.File]::ReadAllText((Join-Path $root 'jwt.key')))
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $head = Encode ([Text.Encoding]::UTF8.GetBytes('{"alg":"RS256","typ":"JWT","kid":"desktop"}'))
    $body = Encode ([Text.Encoding]::UTF8.GetBytes((@{sub='desktop-operator';iat=$now;exp=($now+300);permissions=@('temporal-system:admin')} | ConvertTo-Json -Compress)))
    $inputText = "$head.$body"
    $jwt = "$inputText.$(Encode ($rsa.SignData([Text.Encoding]::UTF8.GetBytes($inputText),[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)))"
} finally { $rsa.Dispose() }
# SDK dependency is the existing frozen Temporal acceptance workspace; no implicit installation.
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Push-Location (Join-Path $repo 'tests/temporal')
try {
    @{token=$jwt;directory=$root;namespace=$Namespace} | ConvertTo-Json -Compress | pnpm exec tsx src/desktop-admin.ts
} finally { Pop-Location }
