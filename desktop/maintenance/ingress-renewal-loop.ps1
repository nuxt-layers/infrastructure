#Requires -Version 7
$ErrorActionPreference='Stop'
$state='/state/status.json'
while ($true) {
    $result=@{observedAt=[datetime]::UtcNow.ToString('o');state='failed';renewed=0}
    try {
        $r=& /worker/configure.ps1 -Operation Ensure -WorkerDirectory /support
        $result.state=$r.state
        $result.renewed=$r.renewed
        $result.revision=$r.revision
    } catch {
        if (Test-Path -LiteralPath /support/routes-write.guard) { $result.state='writer-busy-or-interrupted' }
    }
    $result.observedAt=[datetime]::UtcNow.ToString('o')
    $result | ConvertTo-Json -Compress | Set-Content -LiteralPath "$state.next" -Encoding utf8
    [IO.File]::Move("$state.next",$state,$true)
    Start-Sleep -Seconds 900
}
