#Requires -Version 7
using namespace System.Security.Cryptography
using namespace System.Security.Cryptography.X509Certificates
[CmdletBinding()]
param([ValidateSet('Ensure','Publish','Withdraw')][string]$Operation='Ensure',
      [ValidatePattern('^[a-z][a-z0-9-]{0,61}[a-z0-9]\.development\.test$')][string]$Hostname,
      [ValidatePattern('^[a-z][a-z0-9-]{0,62}$')][string]$TargetAlias,
      [ValidateRange(1,65535)][int]$TargetPort=80,
      [int]$ExpectedRevision=-1,[switch]$AcceptRouteChange,[switch]$AcceptIngressTrustChange,[string]$WorkerDirectory)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($WorkerDirectory) {
    if (-not $IsLinux -or $env:NUXT_LAYERS_INGRESS_WORKER -cne '1' -or $WorkerDirectory -cne '/support' -or $Operation -ne 'Ensure' -or $AcceptRouteChange -or $AcceptIngressTrustChange) { throw 'Worker mode is restricted to existing local certificate renewal.' }
    $dir=$WorkerDirectory
} else {
    if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
    $dir=Join-Path $env:LOCALAPPDATA 'NuxtLayers/support'
}
if (-not (Test-Path -LiteralPath $dir -PathType Container)) { throw 'Provision support directory first.' }
# Exclusive creation is visible on the shared filesystem to both operating
# systems. Do not silently break a stale guard left by an interrupted writer.
$guardPath=Join-Path $dir 'routes-write.guard'
$guard=[IO.File]::Open($guardPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
try {
    $owner=if ($WorkerDirectory) { 'worker' } else { 'host' }
    $bytes=[Text.Encoding]::UTF8.GetBytes($owner)
    $guard.Write($bytes,0,$bytes.Length)
    $guard.Flush($true)
    $caDir = Join-Path $dir 'authority'
    $certDir = Join-Path $dir 'certificates'
    $manifest = Join-Path $dir 'routes.json'
    $caPath = Join-Path $caDir 'ca.crt'
    if ($WorkerDirectory -and (-not (Test-Path -LiteralPath $manifest -PathType Leaf) -or -not (Test-Path -LiteralPath $caPath -PathType Leaf) -or -not (Test-Path -LiteralPath (Join-Path $caDir 'ca.key') -PathType Leaf))) { throw 'Worker must not initialise or replace ingress trust.' }
    if (-not (Test-Path $caDir)) {
        if ((Test-Path (Join-Path $certDir 'ingress.crt')) -and -not $AcceptIngressTrustChange) { throw 'Existing self-signed trust requires explicit AcceptIngressTrustChange.' }
        $null = New-Item -ItemType Directory -Path $caDir
        $key = [RSA]::Create(3072)
        try {
            $request = [CertificateRequest]::new('CN=Nuxt Layers Desktop Ingress CA',$key,[HashAlgorithmName]::SHA256,[RSASignaturePadding]::Pkcs1)
            $request.CertificateExtensions.Add([X509BasicConstraintsExtension]::new($true,$false,0,$true))
            $request.CertificateExtensions.Add([X509KeyUsageExtension]::new([X509KeyUsageFlags]::KeyCertSign -bor [X509KeyUsageFlags]::CrlSign,$true))
            $cert = $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddMinutes(-5),[DateTimeOffset]::UtcNow.AddDays(365))
            try {
                [IO.File]::WriteAllText($caPath,$cert.ExportCertificatePem())
                [IO.File]::WriteAllText((Join-Path $caDir 'ca.key'),$key.ExportPkcs8PrivateKeyPem())
            } finally { $cert.Dispose() }
        } finally { $key.Dispose() }
    }
    $ca = [X509Certificate2]::CreateFromPemFile($caPath,(Join-Path $caDir 'ca.key'))
    try {
        $state = if (Test-Path $manifest) { Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json -AsHashtable } else { @{revision=0;routes=@(@{hostname='ingress.development.test';alias='site';port=80})} }
        $operatorHosts=@('pgadmin','valkey-admin','traefik','seaweed-admin','seaweed-filer','seaweed-master','seaweed-volume','temporal-ui','mailpit') | ForEach-Object { "$_.development.test" }
        if ($Hostname -in $operatorHosts -or @($state.routes | Where-Object hostname -in $operatorHosts).Count) { throw 'Reserved infrastructure administration hostname.' }
        $enabledHosts=@()
        if (Test-Path -LiteralPath (Join-Path $dir 'administration/profile.json')) {
            $enabledHosts=@($operatorHosts | Where-Object { $_ -notin @('temporal-ui.development.test','mailpit.development.test') })
        }
        if ((@($state.operatorRoutes.hostname | Where-Object { $_ } | Sort-Object) -join ',') -cne (@($enabledHosts | Sort-Object) -join ',')) {
            if ($WorkerDirectory) { throw 'Operator route profile change requires host reconciliation.' }
            $state.operatorRoutes=@(foreach ($name in $enabledHosts) {
                $existing=@($state.operatorRoutes | Where-Object hostname -eq $name)
                if ($existing.Count -eq 1) { $existing[0] } else { @{hostname=$name} }
            })
            $state.revision++
        }
        if ($Operation -ne 'Ensure') {
            if (-not $AcceptRouteChange -or $ExpectedRevision -ne $state.revision -or -not $Hostname -or $Hostname -eq 'ingress.development.test') { throw 'Explicit route approval, exact non-fixture hostname and current revision required.' }
            if ($Operation -eq 'Publish') {
                if (-not $TargetAlias) { throw 'Target alias required.' }
                $network = 'nuxt-layers-support_ingress'
                $ids = @(docker ps -q --filter "network=$network")
                $matches = @(foreach ($id in $ids) {
                    $net = (docker inspect --format '{{json .NetworkSettings.Networks}}' $id | Out-String) | ConvertFrom-Json -AsHashtable
                    if ($TargetAlias -in $net[$network].Aliases) { $id }
                })
                if ($matches.Count -ne 1) { throw 'Exactly one running target with the explicit ingress alias required.' }
                $state.routes = @($state.routes | Where-Object hostname -ne $Hostname) + @(@{hostname=$Hostname;alias=$TargetAlias;port=$TargetPort})
            } else {
                if ($Hostname -notin @($state.routes.hostname)) { throw 'No matching route to withdraw.' }
                $state.routes = @($state.routes | Where-Object hostname -ne $Hostname)
            }
            $state.revision++
        }
        if ($state.routes.Count -gt 64 -or @($state.routes | Where-Object hostname -eq 'ingress.development.test').Count -ne 1) { throw 'Invalid local ingress registry.' }
        $routers = @('http:','  routers:')
        $services = @('  services:')
        $certificates = @('tls:','  certificates:')
        $options = @('  options:','    default:','      minVersion: VersionTLS12','      sniStrict: true')
        # The file plugin supplies authoritative NXDOMAIN/NODATA, unlike hosts alone.
        $serial = [uint32]([long]$state.revision + 1)
        $zone = @('$ORIGIN development.test.','$TTL 60',"@ IN SOA ingress.development.test. hostmaster.development.test. ($serial 60 60 3600 60)",'@ IN NS ingress.development.test.')
        $seen = @{}
        $renewed=0
        foreach ($route in (@($state.routes)+@($state.operatorRoutes | Where-Object { $_ }))) {
            $name = [string]$route.hostname
            if ($name -notmatch '^[a-z][a-z0-9-]{0,61}[a-z0-9]\.development\.test$' -or ($name -notin $enabledHosts -and ($route.alias -notmatch '^[a-z][a-z0-9-]{0,62} -or $seen.ContainsKey($name)) { throw 'Invalid or duplicate ingress registry entry.' }
            $seen[$name]=$true
            $id = 'route-' + ($name -split '\.')[0]
            $leafCurrent = $false
            if ($route.certificate -match '^cert-[a-f0-9]{32}$') {
                $path = Join-Path $certDir "$($route.certificate).crt"
                if ((Test-Path $path) -and (Test-Path (Join-Path $certDir "$($route.certificate).key"))) {
                    $pem = (Get-Content -LiteralPath $path -Raw) -replace '-----BEGIN CERTIFICATE-----|-----END CERTIFICATE-----|\s',''
                    $cert = [X509Certificate2]::new([Convert]::FromBase64String($pem))
                    try {
                        $leafCurrent=$cert.NotBefore.ToUniversalTime() -le [datetime]::UtcNow -and $cert.NotAfter.ToUniversalTime() -gt [datetime]::UtcNow.AddDays(7)
                        if ($leafCurrent) {
                            $pair=[X509Certificate2]::CreateFromPemFile($path,(Join-Path $certDir "$($route.certificate).key"))
                            try {
                                $chain=[X509Chain]::new()
                                try {
                                    $chain.ChainPolicy.TrustMode=[X509ChainTrustMode]::CustomRootTrust
                                    $null=$chain.ChainPolicy.CustomTrustStore.Add($ca)
                                    $chain.ChainPolicy.RevocationMode=[X509RevocationMode]::NoCheck
                                    $leafCurrent=$chain.Build($pair) -and $pair.GetNameInfo([X509NameType]::DnsName,$false) -ceq $name
                                } finally { $chain.Dispose() }
                            } finally { $pair.Dispose() }
                        }
                    } finally { $cert.Dispose() }
                }
            }
            if (-not $leafCurrent) {
                $renewed++
                if ($ca.NotAfter.ToUniversalTime() -le [datetime]::UtcNow.AddDays(30)) { throw 'Ingress CA requires controlled renewal.' }
                $key = [RSA]::Create(3072)
                try {
                    $request = [CertificateRequest]::new("CN=$name",$key,[HashAlgorithmName]::SHA256,[RSASignaturePadding]::Pkcs1)
                    $request.CertificateExtensions.Add([X509BasicConstraintsExtension]::new($false,$false,0,$true))
                    $request.CertificateExtensions.Add([X509KeyUsageExtension]::new([X509KeyUsageFlags]::DigitalSignature -bor [X509KeyUsageFlags]::KeyEncipherment,$true))
                    $san = [SubjectAlternativeNameBuilder]::new(); $san.AddDnsName($name); $request.CertificateExtensions.Add($san.Build())
                    $oids = [OidCollection]::new(); $null = $oids.Add([Oid]::new('1.3.6.1.5.5.7.3.1'))
                    $request.CertificateExtensions.Add([X509EnhancedKeyUsageExtension]::new($oids,$true))
                    $serial = [RandomNumberGenerator]::GetBytes(16); $serial[0] = $serial[0] -band 127
                    $leaf = $request.Create($ca,[DateTimeOffset]::UtcNow.AddMinutes(-5),[DateTimeOffset]::UtcNow.AddDays(30),$serial)
                    try {
                        $route.certificate = 'cert-' + [guid]::NewGuid().ToString('N')
                        [IO.File]::WriteAllText((Join-Path $certDir "$($route.certificate).crt"),$leaf.ExportCertificatePem())
                        [IO.File]::WriteAllText((Join-Path $certDir "$($route.certificate).key"),$key.ExportPkcs8PrivateKeyPem())
                    } finally { $leaf.Dispose() }
                } finally { $key.Dispose() }
            }
            if ($name -notin $enabledHosts) {
            $routers += @("    ${id}:",('      rule: "Host(`{0}`)"' -f $name),'      entryPoints: [websecure]',"      service: $id",'      tls:',"        options: $id")
            $services += @("    ${id}:",'      loadBalancer:','        servers:',"          - url: http://$($route.alias):$($route.port)")
            }
            $certificates += @("    - certFile: /certificates/$($route.certificate).crt","      keyFile: /certificates/$($route.certificate).key")
            $options += @("    ${id}:",'      minVersion: VersionTLS12','      sniStrict: true')
            $zone += "$name. IN A 127.0.0.1"
        }
        function Publish-File([string]$Path,[string]$Content) {
            if ((Test-Path -LiteralPath $Path -PathType Leaf) -and [IO.File]::ReadAllText($Path) -ceq $Content) { return }
            $tmp = "$Path.next"
            [IO.File]::WriteAllText($tmp,$Content,[Text.UTF8Encoding]::new($false))
            [IO.File]::Move($tmp,$Path,$true)
        }
        # Desired state is retained before applying route and DNS files.
        Publish-File $manifest ($state | ConvertTo-Json -Depth 8)
        Publish-File (Join-Path $dir 'routes/routes.yaml') (($routers+$services+$certificates+$options) -join "`n")
        Publish-File (Join-Path $dir 'dns/development.test.zone') (($zone -join "`n")+"`n")
        Publish-File (Join-Path $dir 'dns/Corefile.authoritative') @'
development.test:53 {
    file /config/development.test.zone development.test {
        reload 5s
    }
    errors
}
.:53 {
    template IN ANY {
        rcode REFUSED
    }
}
'@
        [pscustomobject]@{revision=$state.revision;desiredRoutes=@($state.routes.hostname);state='desired-written-not-protocol-verified';renewed=$renewed;caPath=$caPath}
    } finally { $ca.Dispose() }
} finally { $guard.Dispose(); Remove-Item -LiteralPath $guardPath -Force }
 -or [int]$route.port -lt 1 -or [int]$route.port -gt 65535)) -or $seen.ContainsKey($name)) { throw 'Invalid or duplicate ingress registry entry.' }
            $seen[$name]=$true
            $id = 'route-' + ($name -split '\.')[0]
            $leafCurrent = $false
            if ($route.certificate -match '^cert-[a-f0-9]{32}$') {
                $path = Join-Path $certDir "$($route.certificate).crt"
                if ((Test-Path $path) -and (Test-Path (Join-Path $certDir "$($route.certificate).key"))) {
                    $pem = (Get-Content -LiteralPath $path -Raw) -replace '-----BEGIN CERTIFICATE-----|-----END CERTIFICATE-----|\s',''
                    $cert = [X509Certificate2]::new([Convert]::FromBase64String($pem))
                    try {
                        $leafCurrent=$cert.NotBefore.ToUniversalTime() -le [datetime]::UtcNow -and $cert.NotAfter.ToUniversalTime() -gt [datetime]::UtcNow.AddDays(7)
                        if ($leafCurrent) {
                            $pair=[X509Certificate2]::CreateFromPemFile($path,(Join-Path $certDir "$($route.certificate).key"))
                            try {
                                $chain=[X509Chain]::new()
                                try {
                                    $chain.ChainPolicy.TrustMode=[X509ChainTrustMode]::CustomRootTrust
                                    $null=$chain.ChainPolicy.CustomTrustStore.Add($ca)
                                    $chain.ChainPolicy.RevocationMode=[X509RevocationMode]::NoCheck
                                    $leafCurrent=$chain.Build($pair) -and $pair.GetNameInfo([X509NameType]::DnsName,$false) -ceq $name
                                } finally { $chain.Dispose() }
                            } finally { $pair.Dispose() }
                        }
                    } finally { $cert.Dispose() }
                }
            }
            if (-not $leafCurrent) {
                $renewed++
                if ($ca.NotAfter.ToUniversalTime() -le [datetime]::UtcNow.AddDays(30)) { throw 'Ingress CA requires controlled renewal.' }
                $key = [RSA]::Create(3072)
                try {
                    $request = [CertificateRequest]::new("CN=$name",$key,[HashAlgorithmName]::SHA256,[RSASignaturePadding]::Pkcs1)
                    $request.CertificateExtensions.Add([X509BasicConstraintsExtension]::new($false,$false,0,$true))
                    $request.CertificateExtensions.Add([X509KeyUsageExtension]::new([X509KeyUsageFlags]::DigitalSignature -bor [X509KeyUsageFlags]::KeyEncipherment,$true))
                    $san = [SubjectAlternativeNameBuilder]::new(); $san.AddDnsName($name); $request.CertificateExtensions.Add($san.Build())
                    $oids = [OidCollection]::new(); $null = $oids.Add([Oid]::new('1.3.6.1.5.5.7.3.1'))
                    $request.CertificateExtensions.Add([X509EnhancedKeyUsageExtension]::new($oids,$true))
                    $serial = [RandomNumberGenerator]::GetBytes(16); $serial[0] = $serial[0] -band 127
                    $leaf = $request.Create($ca,[DateTimeOffset]::UtcNow.AddMinutes(-5),[DateTimeOffset]::UtcNow.AddDays(30),$serial)
                    try {
                        $route.certificate = 'cert-' + [guid]::NewGuid().ToString('N')
                        [IO.File]::WriteAllText((Join-Path $certDir "$($route.certificate).crt"),$leaf.ExportCertificatePem())
                        [IO.File]::WriteAllText((Join-Path $certDir "$($route.certificate).key"),$key.ExportPkcs8PrivateKeyPem())
                    } finally { $leaf.Dispose() }
                } finally { $key.Dispose() }
            }
            $routers += @("    ${id}:",('      rule: "Host(`{0}`)"' -f $name),'      entryPoints: [websecure]',"      service: $id",'      tls:',"        options: $id")
            $services += @("    ${id}:",'      loadBalancer:','        servers:',"          - url: http://$($route.alias):$($route.port)")
            $certificates += @("    - certFile: /certificates/$($route.certificate).crt","      keyFile: /certificates/$($route.certificate).key")
            $options += @("    ${id}:",'      minVersion: VersionTLS12','      sniStrict: true')
            $zone += "$name. IN A 127.0.0.1"
        }
        function Publish-File([string]$Path,[string]$Content) {
            if ((Test-Path -LiteralPath $Path -PathType Leaf) -and [IO.File]::ReadAllText($Path) -ceq $Content) { return }
            $tmp = "$Path.next"
            [IO.File]::WriteAllText($tmp,$Content,[Text.UTF8Encoding]::new($false))
            [IO.File]::Move($tmp,$Path,$true)
        }
        # Desired state is retained before applying route and DNS files.
        Publish-File $manifest ($state | ConvertTo-Json -Depth 8)
        Publish-File (Join-Path $dir 'routes/routes.yaml') (($routers+$services+$certificates+$options) -join "`n")
        Publish-File (Join-Path $dir 'dns/development.test.zone') (($zone -join "`n")+"`n")
        Publish-File (Join-Path $dir 'dns/Corefile.authoritative') @'
development.test:53 {
    file /config/development.test.zone development.test {
        reload 5s
    }
    errors
}
.:53 {
    template IN ANY {
        rcode REFUSED
    }
}
'@
        [pscustomobject]@{revision=$state.revision;desiredRoutes=@($state.routes.hostname);state='desired-written-not-protocol-verified';renewed=$renewed;caPath=$caPath}
    } finally { $ca.Dispose() }
} finally { $guard.Dispose(); Remove-Item -LiteralPath $guardPath -Force }
