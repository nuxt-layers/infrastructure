#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$ImageLock)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
foreach ($name in @('DOCKER_HOST','DOCKER_CONTEXT','COMPOSE_FILE','COMPOSE_PROFILES','COMPOSE_PROJECT_NAME','DESKTOP_SUPPORT_DIR','TRAEFIK_IMAGE','COREDNS_IMAGE')) {
    if (Test-Path "Env:$name") { throw "Unset $name before provisioning." }
}
if ((docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\support'
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
foreach ($name in @('TRAEFIK_IMAGE','COREDNS_IMAGE')) {
    if ($lock[$name] -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') { throw "Reviewed immutable image required: $name" }
}
if (-not (Test-Path $dir)) {
    $null = New-Item -ItemType Directory -Path $dir
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    icacls $dir /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    $null = New-Item -ItemType Directory -Path (Join-Path $dir 'routes'),(Join-Path $dir 'dns'),(Join-Path $dir 'certificates')
    Copy-Item (Join-Path $root 'desktop/support/routes.yaml') (Join-Path $dir 'routes/routes.yaml')
    Copy-Item (Join-Path $root 'desktop/support/Corefile') (Join-Path $dir 'dns/Corefile')
    $key = [Security.Cryptography.RSA]::Create(3072)
    try {
        $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=ingress.development.test',$key,[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $san = [Security.Cryptography.X509Certificates.SubjectAlternativeNameBuilder]::new()
        $san.AddDnsName('ingress.development.test')
        $request.CertificateExtensions.Add($san.Build())
        $request.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new($false,$false,0,$true))
        $request.CertificateExtensions.Add([Security.Cryptography.X509Certificates.X509KeyUsageExtension]::new([Security.Cryptography.X509Certificates.X509KeyUsageFlags]'DigitalSignature, KeyEncipherment',$true))
        $cert = $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddMinutes(-5),[DateTimeOffset]::UtcNow.AddDays(30))
        try {
            [IO.File]::WriteAllText((Join-Path $dir 'certificates/ingress.crt'),$cert.ExportCertificatePem())
            [IO.File]::WriteAllText((Join-Path $dir 'certificates/ingress.key'),$key.ExportPkcs8PrivateKeyPem())
        } finally { $cert.Dispose() }
    } finally { $key.Dispose() }
}
foreach ($file in @('routes/routes.yaml','dns/Corefile','certificates/ingress.crt','certificates/ingress.key')) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir $file) -PathType Leaf)) { throw 'Incomplete support configuration; reconcile first.' }
}
$cert = [Security.Cryptography.X509Certificates.X509Certificate2]::CreateFromPemFile((Join-Path $dir 'certificates/ingress.crt'),(Join-Path $dir 'certificates/ingress.key'))
try { if ($cert.NotAfter.ToUniversalTime() -le [datetime]::UtcNow.AddDays(2)) { throw 'Ingress certificate requires explicit renewal.' } } finally { $cert.Dispose() }
@("DESKTOP_SUPPORT_DIR='$($dir.Replace('\','/'))'","TRAEFIK_IMAGE=$($lock.TRAEFIK_IMAGE)","COREDNS_IMAGE=$($lock.COREDNS_IMAGE)") | Set-Content -LiteralPath (Join-Path $dir 'support.env') -Encoding utf8
$compose = @('compose','--project-name','nuxt-layers-support','--env-file',(Join-Path $dir 'support.env'),'-f',(Join-Path $root 'desktop/compose.support.yaml'))
$config = (docker @compose config --format json | Out-String) | ConvertFrom-Json -AsHashtable
$expected = @{proxy=@('443:8443/tcp');dns=@('5353:53/udp','5353:53/tcp');site=@()}
if (Compare-Object @($expected.Keys | Sort-Object) @($config.services.Keys | Sort-Object)) { throw 'Unexpected supporting services.' }
foreach ($name in $expected.Keys) {
    $s = $config.services[$name]
    if ($s.privileged -or $s.network_mode -eq 'host' -or $s.devices -or $s.restart -ne 'unless-stopped') { throw "Unsafe service: $name" }
    $actual = @($s.ports | Where-Object { $_ } | ForEach-Object {
        if ($_.host_ip -ne '127.0.0.1') { throw 'Unsafe ingress binding.' }
        "$($_.published):$($_.target)/$($_.protocol)"
    })
    if ($actual.Count -ne $expected[$name].Count -or ($actual.Count -and (Compare-Object $actual $expected[$name]))) { throw "Unexpected ports: $name" }
}
Remove-Variable config
docker @compose up -d --wait --wait-timeout 120
Write-Host 'Local ingress started; certificate and DNS protocol acceptance remains required.'
