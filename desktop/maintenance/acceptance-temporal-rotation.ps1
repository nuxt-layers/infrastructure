#Requires -Version 7
using namespace System.Security.Cryptography
using namespace System.Security.Cryptography.X509Certificates
$ErrorActionPreference='Stop'
. /worker/credentials.ps1
. /worker/rotation-stage.ps1
$source='/tmp/original'
$leafStage='/tmp/leaves'
$authorityStage='/tmp/authority'
$null=New-Item -ItemType Directory -Path $source,$leafStage,$authorityStage
New-DesktopTemporalAuthority $source
foreach ($role in @('Reader','Writer','Worker')) {
    $name="fixture-$($role.ToLowerInvariant())"
    $target=Join-Path $source "consumers/$name"
    $null=New-Item -ItemType Directory -Path $target
    Copy-Item "$source/authority/ca.crt" "$target/ca.crt"
    New-DesktopTemporalLeaf "$source/authority" $name $target client $false $true
    $permissions=switch ($role) { Reader { 'nl-fixture:read' } Writer { 'nl-fixture:write' } Worker { 'nl-fixture:write'; 'nl-fixture:worker' } }
    Write-DesktopPrivateText "$target/token.jwt" (New-DesktopTemporalToken "$source/authority" $name $permissions 60)
    @{owner='fixture';role=$role;namespace='nl-fixture';address='127.0.0.1:7233';serverName='temporal';caFile='ca.crt';certificateFile='client.crt';keyFile='client.key';tokenFile='token.jwt'} | ConvertTo-Json | Set-Content "$target/connection.json"
}
function Digest($Directory) {
    @(Get-ChildItem -LiteralPath $Directory -File -Recurse | Sort-Object FullName | ForEach-Object { "$([IO.Path]::GetRelativePath($Directory,$_.FullName)):$((Get-FileHash -LiteralPath $_.FullName).Hash)" }) -join '|'
}
function Decode([string]$Value) {
    $s=$Value.Replace('-','+').Replace('_','/')
    [Convert]::FromBase64String($s.PadRight([int]([math]::Ceiling($s.Length/4)*4),'='))
}
function Test-Leaf($Stage,$Relative,$ExpectedName,$Server,$Client) {
    $pair=[X509Certificate2]::CreateFromPemFile("$Stage/$Relative.crt","$Stage/$Relative.key")
    $ca=[X509Certificate2]::CreateFromPem([IO.File]::ReadAllText("$Stage/authority/ca.crt"))
    $chain=[X509Chain]::new()
    try {
        $chain.ChainPolicy.TrustMode=[X509ChainTrustMode]::CustomRootTrust
        $null=$chain.ChainPolicy.CustomTrustStore.Add($ca)
        $chain.ChainPolicy.RevocationMode=[X509RevocationMode]::NoCheck
        $eku=@($pair.Extensions | Where-Object {$_.Oid.Value -eq '2.5.29.37'} | ForEach-Object {$_.EnhancedKeyUsages} | ForEach-Object Value)
        if (-not $chain.Build($pair) -or -not $pair.HasPrivateKey -or $pair.GetNameInfo([X509NameType]::SimpleName,$false) -cne $ExpectedName -or $pair.NotAfter.ToUniversalTime() -lt [datetime]::UtcNow.AddDays(29) -or (($eku -contains '1.3.6.1.5.5.7.3.1') -ne $Server) -or (($eku -contains '1.3.6.1.5.5.7.3.2') -ne $Client)) { throw 'Rotated leaf identity, chain, key, lifetime or usage differs.' }
        if ($Server -and $pair.GetNameInfo([X509NameType]::DnsName,$false) -cne 'temporal') { throw 'Server SAN differs.' }
        if ((Get-FileHash "$Stage/$Relative.crt").Hash -ceq (Get-FileHash "$source/$Relative.crt").Hash) { throw 'Leaf unchanged.' }
    } finally {$chain.Dispose();$pair.Dispose();$ca.Dispose()}
}
function Verify-Stage($Stage) {
    Test-Leaf $Stage 'server/internode' temporal $true $true
    Test-Leaf $Stage 'server/frontend' temporal $true $false
    Test-Leaf $Stage 'operator/client' desktop-operator $false $true
    $signer=[X509Certificate2]::CreateFromPem([IO.File]::ReadAllText("$Stage/authority/jwt.crt"))
    $rsa=[RSACertificateExtensions]::GetRSAPublicKey($signer)
    try {
        $public=$rsa.ExportParameters($false)
        $jwks=Get-Content "$Stage/public/jwks.json" -Raw | ConvertFrom-Json
        if (@($jwks.keys).Count -ne 1 -or $jwks.keys[0].n -cne (ConvertTo-DesktopBase64Url $public.Modulus) -or $jwks.keys[0].e -cne (ConvertTo-DesktopBase64Url $public.Exponent) -or $jwks.keys[0].kid -cne 'desktop-local-v1') { throw 'JWKS mismatch.' }
        foreach ($role in @('Reader','Writer','Worker')) {
            $name="fixture-$($role.ToLowerInvariant())"
            $relative="consumers/$name"
            Test-Leaf $Stage "$relative/client" $name $false $true
            if ((Get-FileHash "$Stage/$relative/connection.json").Hash -cne (Get-FileHash "$source/$relative/connection.json").Hash -or (Get-FileHash "$Stage/$relative/ca.crt").Hash -cne (Get-FileHash "$Stage/authority/ca.crt").Hash) { throw 'Consumer manifest or trust mismatch.' }
            $parts=[IO.File]::ReadAllText("$Stage/$relative/token.jwt").Split('.')
            if ($parts.Count -ne 3) { throw 'Invalid token.' }
            $p=[Text.Encoding]::UTF8.GetString((Decode $parts[1])) | ConvertFrom-Json
            $h=[Text.Encoding]::UTF8.GetString((Decode $parts[0])) | ConvertFrom-Json
            $expected=switch ($role) { Reader { 'nl-fixture:read' } Writer { 'nl-fixture:write' } Worker { 'nl-fixture:write'; 'nl-fixture:worker' } }
            $now=[datetimeoffset]::UtcNow.ToUnixTimeSeconds()
            if ($h.alg -cne 'RS256' -or $h.kid -cne 'desktop-local-v1' -or $p.sub -cne $name -or $p.exp -lt ($now+3500) -or $p.exp -gt ($now+3600) -or (Compare-Object @($expected | Sort-Object) @($p.permissions | Sort-Object) -CaseSensitive) -or -not $rsa.VerifyData([Text.Encoding]::ASCII.GetBytes("$($parts[0]).$($parts[1])"),(Decode $parts[2]),[HashAlgorithmName]::SHA256,[RSASignaturePadding]::Pkcs1)) { throw 'Rotated token scope or signature differs.' }
        }
    } finally {$rsa.Dispose();$signer.Dispose()}
}
$before=Digest $source
New-DesktopTemporalRotationStage -Directory $source -StageDirectory $leafStage -Scope Leaves
Verify-Stage $leafStage
foreach ($f in @('authority/ca.crt','authority/ca.key','authority/jwt.crt','authority/jwt.key','public/jwks.json')) {
    if ((Get-FileHash "$source/$f").Hash -cne (Get-FileHash "$leafStage/$f").Hash) { throw 'Leaf rotation changed authority.' }
}
New-DesktopTemporalRotationStage -Directory $source -StageDirectory $authorityStage -Scope Authority
Verify-Stage $authorityStage
foreach ($f in @('authority/ca.crt','authority/jwt.crt','public/jwks.json')) {
    if ((Get-FileHash "$source/$f").Hash -ceq (Get-FileHash "$authorityStage/$f").Hash) { throw 'Authority rotation did not change trust.' }
}
if ((Digest $source) -cne $before) { throw 'Source modified during staging.' }
$bad="$source/consumers/fixture-reader/connection.json"
$m=Get-Content $bad -Raw | ConvertFrom-Json
$m.namespace='nl-foreign'
$m | ConvertTo-Json | Set-Content $bad
$invalid='/tmp/invalid-stage'
$null=New-Item -ItemType Directory -Path $invalid
$blocked=$false
try { New-DesktopTemporalRotationStage -Directory $source -StageDirectory $invalid -Scope Leaves } catch { $blocked=$true }
if (-not $blocked) { throw 'Invalid scope accepted.' }
Write-Output 'PASS: isolated Temporal leaf and authority rotation staging preserved scope, verified trust and refused invalid consumer.'
