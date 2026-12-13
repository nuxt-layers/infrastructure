# Dot-source only; candidate builds never mutate installed image tags.
function Invoke-DesktopCandidateBuild {
    param(
        [Parameter(Mandatory)][string]$CandidateName,
        [Parameter(Mandatory)][string]$CandidateTag,
        [Parameter(Mandatory)][string]$GenerationDirectory,
        [Parameter(Mandatory)][scriptblock]$Build
    )
    $metadataPath=Join-Path $GenerationDirectory "$CandidateName.build.json"
    $recordPath=Join-Path $GenerationDirectory "$CandidateName.completed.json"
    if (Test-Path -LiteralPath $recordPath) {
        $record=Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json -AsHashtable
        if ($record.tag -cne $CandidateTag -or $record.imageId -cne (Get-LocalInfrastructureImageId $CandidateTag) -or
            $record.metadataHash -ne (Get-FileHash -LiteralPath $metadataPath -Algorithm SHA256).Hash) {
            throw "Completed candidate $CandidateName differs; reconcile without discarding evidence."
        }
        Write-Host "Validated prepared candidate: $CandidateName"
        return
    }
    # An interrupted build is not a completed checkpoint. Retain its metadata before retry.
    if (Test-Path -LiteralPath $metadataPath) {
        [IO.File]::Move($metadataPath,"$metadataPath.interrupted-$([guid]::NewGuid().ToString('N'))")
    }
    Write-Host "Building candidate: $CandidateName"
    & $Build
    $identity=Get-LocalInfrastructureImageId $CandidateTag
    $metadata=Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json -AsHashtable
    if ($metadata['containerimage.digest'] -cne $identity) {
        throw "Build metadata and candidate manifest differ: $CandidateName"
    }
    @{tag=$CandidateTag;imageId=$identity;metadataHash=(Get-FileHash -LiteralPath $metadataPath -Algorithm SHA256).Hash} |
        ConvertTo-Json -Depth 3 | Set-Content -LiteralPath "$recordPath.next" -Encoding utf8
    [IO.File]::Move("$recordPath.next",$recordPath,$true)
}
