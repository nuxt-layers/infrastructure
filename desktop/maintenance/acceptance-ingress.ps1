#Requires -Version 7
# Disposable ingress authority and expiring leaf. No live trust material.
using namespace System.Security.Cryptography
using namespace System.Security.Cryptography.X509Certificates
[CmdletBinding()]
param([switch]$PrepareHotReload)
$ErrorActionPreference='Stop'
foreach ($name in @('authority','certificates','routes','dns')) { $null=New-Item -ItemType Directory -Path "/support/$name" }
$key=[RSA]::Create(3072)
try {
    $request=[CertificateRequest]::new('CN=Fixture Ingress CA',$key,[HashAlgorithmName]::SHA256,[RSASignaturePadding]::Pkcs1)
    $request.CertificateExtensions.Add([X509BasicConstraintsExtension]::new($true,$false,0,$true))
    $request.CertificateExtensions.Add([X509KeyUsageExtension]::new([X509KeyUsageFlags]::KeyCertSign,$true))
    $ca=$request.CreateSelfSigned([datetimeoffset]::UtcNow.AddDays(-1),[datetimeoffset]::UtcNow.AddDays(365))
    try {
        [IO.File]::WriteAllText('/support/authority/ca.crt',$ca.ExportCertificatePem())
        [IO.File]::WriteAllText('/support/authority/ca.key',$key.ExportPkcs8PrivateKeyPem())
        $leafKey=[RSA]::Create(3072)
        try {
            $req=[CertificateRequest]::new('CN=ingress.development.test',$leafKey,[HashAlgorithmName]::SHA256,[RSASignaturePadding]::Pkcs1)
            $san=[SubjectAlternativeNameBuilder]::new()
            $san.AddDnsName('ingress.development.test')
            $req.CertificateExtensions.Add($san.Build())
            $leaf=$req.Create($ca,[datetimeoffset]::UtcNow.AddMinutes(-10),[datetimeoffset]::UtcNow.AddDays(1),[byte[]]@(1,2,3))
            try {
                $old='cert-00000000000000000000000000000001'
                [IO.File]::WriteAllText("/support/certificates/$old.crt",$leaf.ExportCertificatePem())
                [IO.File]::WriteAllText("/support/certificates/$old.key",$leafKey.ExportPkcs8PrivateKeyPem())
            } finally { $leaf.Dispose() }
        } finally { $leafKey.Dispose() }
    } finally { $ca.Dispose() }
} finally { $key.Dispose() }
@{revision=0;routes=@(@{hostname='ingress.development.test';alias='site';port=80;certificate=$old})} | ConvertTo-Json -Depth 5 | Set-Content /support/routes.json
if ($PrepareHotReload) {
    # Serve the due leaf before exercising the actual renewal implementation.
    @'
http:
  routers:
    route-ingress:
      rule: "Host(`ingress.development.test`)"
      entryPoints: [websecure]
      service: route-ingress
      tls:
        options: route-ingress
  services:
    route-ingress:
      loadBalancer:
        servers:
          - url: http://site:80
tls:
  certificates:
    - certFile: /certificates/cert-00000000000000000000000000000001.crt
      keyFile: /certificates/cert-00000000000000000000000000000001.key
  options:
    default:
      minVersion: VersionTLS12
      sniStrict: true
    route-ingress:
      minVersion: VersionTLS12
      sniStrict: true
'@ | Set-Content /support/routes/routes.yaml -Encoding utf8
    return
}
$before=(Get-FileHash /support/authority/ca.crt).Hash
$r=& /worker/configure.ps1 -WorkerDirectory /support
if ($r.renewed -ne 1 -or $r.revision -ne 0 -or $r.state -ne 'desired-written-not-protocol-verified') { throw 'Due leaf renewal did not occur.' }
$manifest=Get-Content /support/routes.json -Raw | ConvertFrom-Json
$name=$manifest.routes[0].certificate
if ($name -ceq $old -or $name -notmatch '^cert-[a-f0-9]{32}$') { throw 'Certificate identity unchanged or invalid.' }
$pair=[X509Certificate2]::CreateFromPemFile("/support/certificates/$name.crt","/support/certificates/$name.key")
$issuer=[X509Certificate2]::CreateFromPem([IO.File]::ReadAllText('/support/authority/ca.crt'))
$chain=[X509Chain]::new()
try {
    $chain.ChainPolicy.TrustMode=[X509ChainTrustMode]::CustomRootTrust
    $null=$chain.ChainPolicy.CustomTrustStore.Add($issuer)
    $chain.ChainPolicy.RevocationMode=[X509RevocationMode]::NoCheck
    if (-not $chain.Build($pair) -or $pair.GetNameInfo([X509NameType]::DnsName,$false) -cne 'ingress.development.test' -or $pair.NotAfter.ToUniversalTime() -lt [datetime]::UtcNow.AddDays(29)) { throw 'Renewed certificate chain, SAN or lifetime invalid.' }
} finally { $chain.Dispose();$pair.Dispose();$issuer.Dispose() }
if ((Get-FileHash /support/authority/ca.crt).Hash -cne $before -or (Get-Content /support/routes/routes.yaml -Raw) -notmatch [regex]::Escape("/certificates/$name.crt")) { throw 'Trust changed or renewed certificate not published.' }
$r=& /worker/configure.ps1 -WorkerDirectory /support
if ($r.renewed -ne 0) { throw 'Current leaf should not be rotated again.' }
$null=New-Item -ItemType File /support/routes-write.guard
$blocked=$false
try { $null=& /worker/configure.ps1 -WorkerDirectory /support } catch { $blocked=$true }
if (-not $blocked -or -not (Test-Path /support/routes-write.guard)) { throw 'Competing writer guard not respected.' }
Write-Output 'PASS: isolated ingress renewal preserved CA, verified renewed leaf chain and refused concurrent writer.'
