#Requires -Version 7
# Runs only in a disposable, network-disabled fixture container.
$ErrorActionPreference='Stop'
. /worker/credentials.ps1
$null=New-Item -ItemType Directory -Path /tmp/authority-fixture
New-DesktopTemporalAuthority /tmp/authority-fixture
Copy-Item /tmp/authority-fixture/authority/jwt.crt /signer/jwt.crt
Copy-Item /tmp/authority-fixture/authority/jwt.key /signer/jwt.key
function Decode([string]$Value) {
    $s=$Value.Replace('-','+').Replace('_','/')
    [Convert]::FromBase64String($s.PadRight([int]([math]::Ceiling($s.Length/4)*4),'='))
}
function AssertToken([string]$Role) {
    $name="acceptance-$($Role.ToLowerInvariant())"
    $path="/consumers/$name/token.jwt"
    $parts=([IO.File]::ReadAllText($path)).Split('.')
    if ($parts.Count -ne 3) { throw 'Invalid JWT structure.' }
    $header=[Text.Encoding]::UTF8.GetString((Decode $parts[0])) | ConvertFrom-Json
    $payload=[Text.Encoding]::UTF8.GetString((Decode $parts[1])) | ConvertFrom-Json
    $expected=switch ($Role) {
        Reader { 'nl-acceptance:read' }
        Writer { 'nl-acceptance:write' }
        Worker { 'nl-acceptance:write'; 'nl-acceptance:worker' }
    }
    $now=[datetimeoffset]::UtcNow.ToUnixTimeSeconds()
    if ($header.alg -cne 'RS256' -or $header.kid -cne 'desktop-local-v1' -or $payload.sub -cne $name -or $payload.iat -gt $now -or $payload.iat -lt ($now-120) -or $payload.exp -lt ($now+3500) -or $payload.exp -gt ($now+3600) -or @($payload.permissions).Count -ne @($expected).Count -or (Compare-Object @($expected | Sort-Object) @($payload.permissions | Sort-Object) -CaseSensitive)) { throw 'Token scope or lifetime mismatch.' }
    $cert=[Security.Cryptography.X509Certificates.X509Certificate2]::CreateFromPem([IO.File]::ReadAllText('/signer/jwt.crt'))
    $key=[Security.Cryptography.X509Certificates.RSACertificateExtensions]::GetRSAPublicKey($cert)
    try {
        if (-not $key.VerifyData([Text.Encoding]::ASCII.GetBytes("$($parts[0]).$($parts[1])"),(Decode $parts[2]),[Security.Cryptography.HashAlgorithmName]::SHA256,[Security.Cryptography.RSASignaturePadding]::Pkcs1)) { throw 'Token signature mismatch.' }
    } finally { $key.Dispose();$cert.Dispose() }
    (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash
}
function InvokeCycle([string]$ExpectedState,[int]$Failed) {
    if (Test-Path /state/status.json) { Remove-Item /state/status.json }
    $p=Start-Process -FilePath (Get-Command pwsh).Source -ArgumentList '-NoLogo','-NoProfile','-NonInteractive','-File','/worker/loop.ps1' -NoNewWindow -PassThru
    try {
        for ($i=0;$i -lt 45;$i++) {
            if (Test-Path /state/status.json) {
                $status=Get-Content /state/status.json -Raw | ConvertFrom-Json
                if ($status.state -cne $ExpectedState -or $status.refreshed -ne 3 -or $status.failed -ne $Failed) { throw 'Unexpected worker outcome.' }
                return
            }
            if ($p.HasExited) { throw 'Worker exited before publishing evidence.' }
            Start-Sleep -Seconds 1
        }
        throw 'Worker did not publish evidence.'
    } finally {
        if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force; $p.WaitForExit() }
        $p.Dispose()
    }
}
foreach ($role in @('Reader','Writer','Worker')) {
    $name="acceptance-$($role.ToLowerInvariant())"
    $target="/consumers/$name"
    $null=New-Item -ItemType Directory -Path $target
    New-DesktopTemporalLeaf /tmp/authority-fixture/authority $name $target client $false $true
    Write-DesktopPrivateText "$target/token.jwt" (New-DesktopTemporalToken /signer $name @('nl-acceptance:read') 1)
    @{owner='acceptance';role=$role;namespace='nl-acceptance'} | ConvertTo-Json | Set-Content "$target/connection.json"
}
$null=New-Item -ItemType Directory -Path /consumers/invalid-reader
Copy-Item /consumers/acceptance-reader/client.crt /consumers/invalid-reader/client.crt
@{owner='invalid';role='Reader';namespace='nl-other'} | ConvertTo-Json | Set-Content /consumers/invalid-reader/connection.json
InvokeCycle degraded 1
if (Test-Path /consumers/invalid-reader/token.jwt) { throw 'Invalid manifest received a token.' }
$before=@{}
foreach ($role in @('Reader','Writer','Worker')) { $before[$role]=AssertToken $role }
Remove-Item /consumers/invalid-reader -Recurse -Force
Start-Sleep -Seconds 2
InvokeCycle observed 0
foreach ($role in @('Reader','Writer','Worker')) {
    if ((AssertToken $role) -ceq $before[$role]) { throw 'Token was not replaced on next cycle.' }
}
Write-Output 'PASS: isolated token worker renewed signed scoped credentials twice; invalid namespace rejected.'
