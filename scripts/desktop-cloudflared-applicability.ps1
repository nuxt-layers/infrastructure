# This is one owner-approved applicability determination, not a general exception mechanism.
function Get-DesktopCloudflaredDecision {
    $path=Join-Path $PSScriptRoot '../desktop/security/cloudflared-applicability.json'
    $decision=Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
    if ($decision.schemaVersion -ne 1 -or $decision.advisory -cne 'CVE-2020-24356' -or
        $decision.decision -cne 'not_affected' -or $decision.imageRole -cne 'candidate-coolify') {
        throw 'Unexpected cloudflared applicability policy.'
    }
    return @{policy=$decision;hash=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}
}

# Only the exact, sole reported fixable high association is eligible. A changed
# scanner format, package identity, location, advisory or additional finding blocks.
function Get-CloudflaredRawFinding {
    param([string]$ImageId,[string]$RawReport,[System.Collections.IDictionary]$Decision)
    $raw=Get-Content -LiteralPath $RawReport -Raw
    $raw=[regex]::Replace($raw,'\x1b\[[0-?]*[ -/]*[@-~]','')
    $findings=[regex]::Matches($raw,'(?m)^[ \t]*\S+[ \t]+(HIGH|CRITICAL)[ \t]+([A-Z0-9-]+)[ \t]')
    $packages=[regex]::Matches($raw,'(?m)^[ \t]*(pkg:\S+)[ \t]*\r?$')
    $locations=[regex]::Matches($raw,'(?m)^[ \t]*(/\S+)(?:[ \t]+\(evident by\))?[ \t]*\r?$')
    $platform=[regex]::Match($raw,'(?m)^[ \t]*platform[ \t]*[│|][ \t]*(linux/(?:amd64|arm64))[ \t]*\r?$')
    $digest=[regex]::Match($raw,'(?m)^[ \t]*digest[ \t]*[│|][ \t]*(?:sha256:)?([a-f0-9]{12,64})[ \t]*\r?$')
    if ($findings.Count -ne 1 -or $findings[0].Groups[1].Value -cne 'HIGH' -or
        $findings[0].Groups[2].Value -cne $Decision.advisory -or $packages.Count -ne 1 -or
        $packages[0].Groups[1].Value -cne $Decision.package -or -not $locations.Count -or
        @($locations | Where-Object { $_.Groups[1].Value -cne $Decision.path }).Count -or
        -not $platform.Success -or -not $digest.Success -or
        -not $raw.Contains("local://$ImageId",[StringComparison]::Ordinal) -or
        $raw -notmatch '(?m)^[ \t]*1 vulnerabilit(?:y|ies) found in 1 packages?[ \t]*\r?$' -or
        $raw -notmatch '(?m)^[ \t]*CRITICAL[ \t]+0[ \t]*\r?$' -or
        $raw -notmatch '(?m)^[ \t]*HIGH[ \t]+1[ \t]*\r?$') { return $null }
    return @{platform=$platform.Groups[1].Value;digestPrefix=$digest.Groups[1].Value}
}

# Read the installed binary without executing the image or mounting host paths.
# The container's platform-specific OCI descriptor is the OpenVEX product digest.
function Get-CloudflaredBinaryEvidence {
    param([string]$ImageId,[string]$Platform,[System.Collections.IDictionary]$Decision)
    if ($ImageId -notmatch '^sha256:[a-f0-9]{64}$' -or $Platform -notin @('linux/amd64','linux/arm64')) { throw 'Unapproved cloudflared image or platform.' }
    $inspection=(docker image inspect --platform $Platform --format '{{json .}}' $ImageId | Out-String) | ConvertFrom-Json -AsHashtable
    if ("$($inspection.Os)/$($inspection.Architecture)" -cne $Platform -or (Get-LocalInfrastructureImageId $ImageId) -cne $ImageId) { throw 'Cloudflared image platform or identity differs.' }
    $temporary=Join-Path ([IO.Path]::GetTempPath()) ("nuxt-layers-cloudflared-"+[guid]::NewGuid().ToString('N'))
    $null=New-Item -ItemType Directory -Path $temporary
    $container=$null
    try {
        $container=(docker create --pull never --platform $Platform --network none --read-only --entrypoint $Decision.path $ImageId | Out-String).Trim()
        if ($container -notmatch '^[a-f0-9]{64}$') { throw 'Cannot identify temporary inspection container.' }
        $observed=(docker container inspect --format '{{json .}}' $container | Out-String) | ConvertFrom-Json -AsHashtable
        $manifest=[string]$observed.ImageManifestDescriptor.digest
        if ($observed.Config.Image -cne $ImageId -or $observed.State.Running -ne $false -or $manifest -notmatch '^sha256:[a-f0-9]{64}$') {
            throw 'Cannot establish the exact non-running inspection container and platform manifest.'
        }
        $binary=Join-Path $temporary 'cloudflared'
        docker cp "${container}:$($Decision.path)" $binary | Out-Null
        $hash=(Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($hash -cne $Decision.sha256[$Platform]) { throw 'Cloudflared binary differs from the approved upstream Linux release.' }
        return [ordered]@{imageId=$ImageId;platform=$Platform;manifestDigest=$manifest;binarySha256=$hash}
    } finally {
        try {
            if ($container -match '^[a-f0-9]{64}$') { docker rm -v $container | Out-Null }
        } finally {
            Remove-Item -LiteralPath $temporary -Recurse -Force
        }
    }
}

function New-CloudflaredVexDocument {
    param([System.Collections.IDictionary]$Decision,[System.Collections.IDictionary]$Evidence,[string]$Timestamp)
    return [ordered]@{
        '@context'='https://openvex.dev/ns/v0.2.0'
        '@id'="https://github.com/nuxt-layers/infrastructure/vex/$($Decision.advisory)/$($Evidence.manifestDigest.Substring(7))"
        author=$Decision.author;timestamp=$Timestamp;version=1
        statements=@([ordered]@{
            vulnerability=@{name=$Decision.advisory}
            products=@([ordered]@{
                '@id'="pkg:docker/$($Decision.imageRepository)@$($Evidence.manifestDigest)"
                subcomponents=@(@{'@id'=$Decision.package})
            })
            status=$Decision.decision;justification=$Decision.justification;impact_statement=$Decision.impactStatement
            timestamp=$Timestamp
        })
    }
}

# Re-establish the claim independently at the installation/retirement gate.
function Assert-CloudflaredApplicabilityEvidence {
    param([System.Collections.IDictionary]$Item,[string]$Directory)
    if ($Item.name -cne 'candidate-coolify' -or $Item.role -cne 'runtime' -or
        $Item.state -cne 'reviewed-not-affected' -or $Item.fixableExitCode -ne 2 -or $Item.effectiveFixableExitCode -ne 0) {
        throw 'Invalid applicability assessment state.'
    }
    $approval=Get-DesktopCloudflaredDecision
    $policy=$approval.policy
    $finding=Get-CloudflaredRawFinding $Item.imageId (Join-Path $Directory "$($Item.name).fixable.txt") $policy
    if (-not $finding -or $Item.applicability.policyHash -cne $approval.hash) { throw 'Raw finding or approved applicability policy differs.' }
    $evidence=Get-CloudflaredBinaryEvidence $Item.imageId $finding.platform $policy
    foreach ($key in $evidence.Keys) {
        if ($Item.applicability[$key] -cne $evidence[$key]) { throw "Cloudflared applicability evidence differs: $key" }
    }
    if (-not $evidence.manifestDigest.Substring(7).StartsWith($finding.digestPrefix,[StringComparison]::Ordinal)) { throw 'Scanner platform digest differs.' }
    if ($Item.applicability.timestampUnixMs -isnot [long] -and $Item.applicability.timestampUnixMs -isnot [int]) { throw 'Missing applicability timestamp.' }
    $timestamp=[datetimeoffset]::FromUnixTimeMilliseconds([long]$Item.applicability.timestampUnixMs)
    if ($timestamp -gt [datetimeoffset]::UtcNow.AddMinutes(1) -or $timestamp -lt [datetimeoffset]::UtcNow.AddHours(-24)) { throw 'Cloudflared applicability evidence is stale.' }
    $expected=New-CloudflaredVexDocument $policy $evidence ($timestamp.ToString('o'))
    $actual=(Get-Content -LiteralPath (Join-Path $Directory "$($Item.name).openvex.json") -Raw).Trim()
    if ($actual -cne ($expected | ConvertTo-Json -Depth 12).Trim()) { throw 'Retained OpenVEX statement differs from approved evidence.' }
}
