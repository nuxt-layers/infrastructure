using namespace System.Security.Cryptography
using namespace System.Security.Cryptography.X509Certificates
function ConvertTo-DesktopBase64Url([byte[]]$Bytes) {
    [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+','-').Replace('/','_')
}
function Write-DesktopPrivateText([string]$Path,[string]$Value) {
    [IO.File]::WriteAllText($Path,$Value,[Text.UTF8Encoding]::new($false))
}
function New-DesktopTemporalLeaf([string]$AuthorityDirectory,[string]$Name,[string]$Target,[string]$File,[bool]$Server,[bool]$Client) {
    $issuer = [X509Certificate2]::CreateFromPemFile((Join-Path $AuthorityDirectory 'ca.crt'),(Join-Path $AuthorityDirectory 'ca.key'))
    $key = [RSA]::Create(3072)
    try {
        $now = [DateTimeOffset]::UtcNow.AddMinutes(-5)
        $end = [DateTimeOffset]::UtcNow.AddDays(30)
        if ($issuer.NotAfter.ToUniversalTime() -le $end.UtcDateTime) { throw 'Temporal CA renewal required.' }
        $req = [CertificateRequest]::new("CN=$Name",$key,[HashAlgorithmName]::SHA256,[RSASignaturePadding]::Pkcs1)
        $req.CertificateExtensions.Add([X509BasicConstraintsExtension]::new($false,$false,0,$true))
        $req.CertificateExtensions.Add([X509KeyUsageExtension]::new([X509KeyUsageFlags]::DigitalSignature -bor [X509KeyUsageFlags]::KeyEncipherment,$true))
        $oids = [OidCollection]::new()
        if ($Server) {
            $null = $oids.Add([Oid]::new('1.3.6.1.5.5.7.3.1'))
            $san = [SubjectAlternativeNameBuilder]::new()
            $san.AddDnsName('temporal')
            $san.AddIpAddress([Net.IPAddress]::Loopback)
            $req.CertificateExtensions.Add($san.Build())
        }
        if ($Client) { $null = $oids.Add([Oid]::new('1.3.6.1.5.5.7.3.2')) }
        $req.CertificateExtensions.Add([X509EnhancedKeyUsageExtension]::new($oids,$true))
        $serial = [RandomNumberGenerator]::GetBytes(16)
        $serial[0] = $serial[0] -band 127
        $leaf = $req.Create($issuer,$now,$end,$serial)
        try {
            Write-DesktopPrivateText (Join-Path $Target "$File.crt") $leaf.ExportCertificatePem()
            Write-DesktopPrivateText (Join-Path $Target "$File.key") $key.ExportPkcs8PrivateKeyPem()
        } finally { $leaf.Dispose() }
    } finally { $key.Dispose(); $issuer.Dispose() }
}
function New-DesktopTemporalToken([string]$AuthorityDirectory,[string]$Subject,[string[]]$Permissions,[int]$Minutes) {
    if ($Minutes -lt 1 -or $Minutes -gt 60) { throw 'Token lifetime outside local policy.' }
    $signer = [X509Certificate2]::CreateFromPemFile((Join-Path $AuthorityDirectory 'jwt.crt'),(Join-Path $AuthorityDirectory 'jwt.key'))
    $key = [RSACertificateExtensions]::GetRSAPrivateKey($signer)
    try {
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $header = @{alg='RS256';typ='JWT';kid='desktop-local-v1'} | ConvertTo-Json -Compress
        $payload = @{sub=$Subject;iat=($now-30);exp=($now+60*$Minutes);permissions=@($Permissions)} | ConvertTo-Json -Compress
        $signed = (ConvertTo-DesktopBase64Url ([Text.Encoding]::UTF8.GetBytes($header))) + '.' + (ConvertTo-DesktopBase64Url ([Text.Encoding]::UTF8.GetBytes($payload)))
        $signed + '.' + (ConvertTo-DesktopBase64Url ($key.SignData([Text.Encoding]::ASCII.GetBytes($signed),[HashAlgorithmName]::SHA256,[RSASignaturePadding]::Pkcs1)))
    } finally { $key.Dispose(); $signer.Dispose() }
}
function Assert-DesktopTemporalCertificate([string]$Path) {
    $pem = (Get-Content -LiteralPath $Path -Raw) -replace '-----BEGIN CERTIFICATE-----|-----END CERTIFICATE-----|\s',''
    $cert = [X509Certificate2]::new([Convert]::FromBase64String($pem))
    try {
        if ($cert.NotAfter.ToUniversalTime() -le [datetime]::UtcNow.AddDays(2) -or $cert.NotBefore.ToUniversalTime() -gt [datetime]::UtcNow) { throw 'Temporal certificate expired or requires explicit renewal.' }
    } finally { $cert.Dispose() }
}

function New-DesktopTemporalAuthority([string]$dir) {
    foreach ($name in @('authority','public','server','operator','consumers')) { $null = New-Item -ItemType Directory -Path (Join-Path $dir $name) }
    $authority = Join-Path $dir 'authority'
    $key = [RSA]::Create(3072)
    try {
        $req = [CertificateRequest]::new('CN=Nuxt Layers Desktop Temporal CA',$key,[HashAlgorithmName]::SHA256,[RSASignaturePadding]::Pkcs1)
        $req.CertificateExtensions.Add([X509BasicConstraintsExtension]::new($true,$false,0,$true))
        $req.CertificateExtensions.Add([X509KeyUsageExtension]::new([X509KeyUsageFlags]::KeyCertSign -bor [X509KeyUsageFlags]::CrlSign,$true))
        $cert = $req.CreateSelfSigned([DateTimeOffset]::UtcNow.AddMinutes(-5),[DateTimeOffset]::UtcNow.AddDays(365))
        try {
            Write-DesktopPrivateText (Join-Path $authority 'ca.crt') $cert.ExportCertificatePem()
            Write-DesktopPrivateText (Join-Path $authority 'ca.key') $key.ExportPkcs8PrivateKeyPem()
        } finally { $cert.Dispose() }
    } finally { $key.Dispose() }
    $signer = [RSA]::Create(3072)
    try {
        Write-DesktopPrivateText (Join-Path $authority 'jwt.key') $signer.ExportPkcs8PrivateKeyPem()
        $signingRequest = [CertificateRequest]::new('CN=Desktop local JWT signer',$signer,[HashAlgorithmName]::SHA256,[RSASignaturePadding]::Pkcs1)
        $signingCertificate = $signingRequest.CreateSelfSigned([DateTimeOffset]::UtcNow.AddMinutes(-5),[DateTimeOffset]::UtcNow.AddDays(365))
        try { Write-DesktopPrivateText (Join-Path $authority 'jwt.crt') $signingCertificate.ExportCertificatePem() } finally { $signingCertificate.Dispose() }
        $public = $signer.ExportParameters($false)
        $jwks = @{keys=@(@{kty='RSA';kid='desktop-local-v1';alg='RS256';use='sig';n=(ConvertTo-DesktopBase64Url $public.Modulus);e=(ConvertTo-DesktopBase64Url $public.Exponent)})} | ConvertTo-Json -Depth 5 -Compress
        Write-DesktopPrivateText (Join-Path $dir 'public/jwks.json') $jwks
    } finally { $signer.Dispose() }
    foreach ($folder in @('server','operator')) { Copy-Item -LiteralPath (Join-Path $authority 'ca.crt') -Destination (Join-Path $dir "$folder/ca.crt") }
    New-DesktopTemporalLeaf $authority 'temporal' (Join-Path $dir 'server') 'internode' $true $true
    New-DesktopTemporalLeaf $authority 'temporal' (Join-Path $dir 'server') 'frontend' $true $false
    New-DesktopTemporalLeaf $authority 'desktop-operator' (Join-Path $dir 'operator') 'client' $false $true
}
 
# The infrastructure operator can inspect workflow state across namespaces, but
# cannot mutate it. Keep the bearer server-side in the private gateway.
function Write-DesktopTemporalUiRoute([string]$AuthorityDirectory,[string]$GatewayDirectory) {
    $token=New-DesktopTemporalToken $AuthorityDirectory 'desktop-ui-reader' @('temporal-system:read') 30
    $route=@'
http:
  routers:
    ui:
      rule: "Host(`temporal-ui.development.test`)"
      entryPoints: [ui]
      service: ui
      middlewares: [operator-auth, scoped-token]
  middlewares:
    operator-auth:
      basicAuth:
        usersFile: /operator-gate/users
        removeHeader: true
        realm: Nuxt Layers infrastructure operators
    scoped-token:
      headers:
        customRequestHeaders:
          Authorization: "Bearer TOKEN_PLACEHOLDER"
          X-Forwarded-Proto: "https"
          Grpc-Metadata-Authorization: ""
          Authorization-Extras: ""
          Grpc-Metadata-Authorization-Extras: ""
          Caller-Type: ""
          Grpc-Metadata-Caller-Type: ""
  services:
    ui:
      loadBalancer:
        servers: [{url: "http://temporal-ui:8080"}]
'@
    $path=Join-Path $GatewayDirectory 'route.yaml'
    Write-DesktopPrivateText "$path.next" ($route.Replace('TOKEN_PLACEHOLDER',$token))
    [IO.File]::Move("$path.next",$path,$true)
}
