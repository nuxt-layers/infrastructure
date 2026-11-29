#Requires -Version 7
using namespace System.Security.Cryptography
using namespace System.Security.Cryptography.X509Certificates
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
. (Join-Path $PSScriptRoot '../desktop/temporal/credentials.ps1')
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
if ($lock.TEMPORAL_ADMIN_IMAGE -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') { throw 'Reviewed Temporal admin CLI digest required.' }
$development = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
if (-not (Test-Path (Join-Path $development 'development.env'))) { throw 'Provision protected development configuration first.' }
$dir = Join-Path $development 'temporal-security'
$guard = [IO.File]::Open((Join-Path $development 'temporal-security.lock'),'OpenOrCreate','ReadWrite','None')
try {
    if (-not (Test-Path $dir)) {
        $null = New-Item -ItemType Directory -Path $dir
        $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
        icacls $dir /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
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
        Write-DesktopPrivateText (Join-Path $dir 'admin-image') $lock.TEMPORAL_ADMIN_IMAGE
    }
    foreach ($file in @('authority/ca.crt','authority/ca.key','authority/jwt.key','authority/jwt.crt','public/jwks.json','server/ca.crt','server/internode.crt','server/internode.key','server/frontend.crt','server/frontend.key','operator/ca.crt','operator/client.crt','operator/client.key','admin-image')) {
        if (-not (Test-Path -LiteralPath (Join-Path $dir $file) -PathType Leaf)) { throw 'Incomplete Temporal security state; reconcile without regenerating keys.' }
    }
    foreach ($file in @('authority/ca.crt','server/internode.crt','server/frontend.crt','operator/client.crt')) { Assert-DesktopTemporalCertificate (Join-Path $dir $file) }
    if ((Get-Content -LiteralPath (Join-Path $dir 'admin-image') -Raw) -ne $lock.TEMPORAL_ADMIN_IMAGE) { throw 'Reviewed CLI image differs from persisted configuration.' }
    Write-DesktopPrivateText (Join-Path $dir 'enabled') 'desktop-h2-v1'
} finally { $guard.Dispose() }
