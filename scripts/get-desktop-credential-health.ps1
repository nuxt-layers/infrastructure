#Requires -Version 7
$ErrorActionPreference='Stop'
$base=Join-Path $env:LOCALAPPDATA 'NuxtLayers'
$dir=Join-Path $base 'development/temporal-security'
if (-not (Test-Path (Join-Path $dir 'enabled'))) { throw 'Temporal security not configured.' }
$files=@('authority/ca.crt','authority/jwt.crt','server/internode.crt','server/frontend.crt','operator/client.crt')
$files+=@(Get-ChildItem -LiteralPath (Join-Path $dir 'consumers') -Directory | ForEach-Object { "consumers/$($_.Name)/client.crt" })
if (Test-Path -LiteralPath (Join-Path $dir 'ui-client')) { $files+='ui-client/client.crt' }
$now=[datetime]::UtcNow
$results=foreach ($file in $files) {
    $path=Join-Path $dir $file
    $pem=(Get-Content -LiteralPath $path -Raw) -replace '-----BEGIN CERTIFICATE-----|-----END CERTIFICATE-----|\s',''
    $cert=[Security.Cryptography.X509Certificates.X509Certificate2]::new([Convert]::FromBase64String($pem))
    try {
        $days=($cert.NotAfter.ToUniversalTime()-$now).TotalDays
        $state=if ($cert.NotBefore.ToUniversalTime() -gt $now -or $days -le 0) {'invalid'} elseif ($days -le 7) {'renewal-required'} else {'current'}
        [pscustomobject]@{resource=$file;expiresAt=$cert.NotAfter.ToUniversalTime().ToString('o');state=$state}
    } finally { $cert.Dispose() }
}
$results | ConvertTo-Json -Depth 4
