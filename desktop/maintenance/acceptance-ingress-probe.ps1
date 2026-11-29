#Requires -Version 7
using namespace System.Security.Cryptography.X509Certificates
using namespace System.Net.Security
$ErrorActionPreference='Stop'
$ca=[X509Certificate2]::CreateFromPem([IO.File]::ReadAllText('/trust/ca.crt'))
$expected=$env:EXPECTED_LEAF
if ($expected -notmatch '^[A-Fa-f0-9]{64}$') { throw 'Expected leaf fingerprint required.' }
try {
    for ($i=0;$i -lt 30;$i++) {
        $tcp=[Net.Sockets.TcpClient]::new()
        $ssl=$null
        try {
            $tcp.ConnectAsync('proxy',8443).WaitAsync([timespan]::FromSeconds(3)).GetAwaiter().GetResult()
            $tcp.ReceiveTimeout=3000
            $tcp.SendTimeout=3000
            $ssl=[SslStream]::new($tcp.GetStream(),$false)
            $policy=[X509ChainPolicy]::new()
            $policy.TrustMode=[X509ChainTrustMode]::CustomRootTrust
            $null=$policy.CustomTrustStore.Add($ca)
            $policy.RevocationMode=[X509RevocationMode]::NoCheck
            $options=[SslClientAuthenticationOptions]::new()
            $options.TargetHost='ingress.development.test'
            $options.CertificateChainPolicy=$policy
            $ssl.AuthenticateAsClientAsync($options).WaitAsync([timespan]::FromSeconds(3)).GetAwaiter().GetResult()
            $peer=[X509Certificate2]::new($ssl.RemoteCertificate)
            try { if ($peer.GetCertHashString([Security.Cryptography.HashAlgorithmName]::SHA256) -cne $expected) { throw 'Expected leaf not yet served.' } } finally { $peer.Dispose() }
            $req=[Text.Encoding]::ASCII.GetBytes("GET /health HTTP/1.1`r`nHost: ingress.development.test`r`nConnection: close`r`n`r`n")
            $ssl.Write($req,0,$req.Length)
            $reader=[IO.StreamReader]::new($ssl)
            try { if ($reader.ReadLine() -notmatch '^HTTP/1\.[01] 200(?: |$)') { throw 'Fixture route unavailable.' } } finally { $reader.Dispose() }
            Write-Output 'PASS: expected trusted TLS leaf and HTTP route observed.'
            return
        } catch {
            if ($i -eq 29) { throw }
            Start-Sleep -Seconds 1
        } finally { if ($ssl) { $ssl.Dispose() };$tcp.Dispose() }
    }
} finally {$ca.Dispose()}
