#Requires -Version 7
$ErrorActionPreference='Stop'
. /worker/credentials.ps1
$state='/state/status.json'
function Publish([string]$Outcome,[int]$Count,[int]$Failed) {
    @{observedAt=[datetime]::UtcNow.ToString('o');state=$Outcome;refreshed=$Count;failed=$Failed} |
        ConvertTo-Json -Compress | Set-Content -LiteralPath "$state.next" -Encoding utf8
    [IO.File]::Move("$state.next",$state,$true)
}
while ($true) {
    $count=0
    $failed=0
    try {
        foreach ($folder in Get-ChildItem -LiteralPath /consumers -Directory) {
            try {
                if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Invalid consumer directory.' }
                $manifest=Join-Path $folder.FullName 'connection.json'
                # Provisioning publishes the manifest last. Never issue a token
                # for an incomplete or unrecognised consumer.
                if (-not (Test-Path -LiteralPath $manifest -PathType Leaf)) { continue }
                foreach ($name in @('connection.json','client.crt','token.jwt','token.jwt.next')) {
                    $file=Join-Path $folder.FullName $name
                    if ((Test-Path -LiteralPath $file) -and ((Get-Item -LiteralPath $file -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unexpected consumer file.' }
                }
                $m=Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json
                if ($m.owner -notmatch '^[a-z][a-z0-9-]{1,29}[a-z0-9]$' -or $m.role -notin @('Reader','Writer','Worker') -or $m.namespace -cne "nl-$($m.owner)" -or $folder.Name -cne "$($m.owner)-$($m.role.ToLowerInvariant())") { throw 'Unexpected scoped consumer manifest.' }
                Assert-DesktopTemporalCertificate (Join-Path $folder.FullName 'client.crt')
                $namespace=$m.namespace
                $permissions=switch ($m.role) {
                    Reader { @("${namespace}:read") }
                    Writer { @("${namespace}:write") }
                    Worker { @("${namespace}:write","${namespace}:worker") }
                }
                $path=Join-Path $folder.FullName 'token.jwt'
                Write-DesktopPrivateText "$path.next" (New-DesktopTemporalToken /signer $folder.Name $permissions 60)
                [IO.File]::Move("$path.next",$path,$true)
                $count++
            } catch { $failed++ }
        }
        if (Test-Path -LiteralPath /ui-gateway -PathType Container) {
            try { Write-DesktopTemporalUiRoute /signer /ui-gateway; $count++ } catch { $failed++ }
        }
        $outcome=if ($failed) { 'degraded' } else { 'observed' }
        Publish $outcome $count $failed
    } catch { Publish 'failed' $count ($failed+1) }
    Start-Sleep -Seconds 600
}
