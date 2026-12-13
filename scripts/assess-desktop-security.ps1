#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PreparedPlan,
    [string]$ReportRoot
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
Assert-DesktopInfrastructureEngine
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$planPath=(Resolve-Path -LiteralPath $PreparedPlan).Path
$plan=Get-Content -Raw -LiteralPath $planPath | ConvertFrom-Json -AsHashtable
if ($plan.schemaVersion -ne 1 -or $plan.revision -notmatch '^[a-f0-9]{40}$' -or
    $plan.lockHash -ne (Get-FileHash -LiteralPath $plan.imageLock -Algorithm SHA256).Hash) {
    throw 'Prepared plan or image lock integrity mismatch.'
}
$lock=Get-Content -Raw -LiteralPath $plan.imageLock | ConvertFrom-Json -AsHashtable
$references=[ordered]@{}
foreach ($name in @($lock.Keys | Sort-Object)) {
    if ($name -notlike '*_IMAGE') { continue }
    if ($name -notmatch '^[A-Z0-9_]+$' -or $lock[$name] -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$') {
        throw "Invalid locked reference: $name"
    }
    $references[$name]=$lock[$name]
}
foreach ($name in @('application','applicationBackup','temporalBackup','coolify','management')) {
    if ($plan.images[$name] -notmatch '^sha256:[a-f0-9]{64}$') { throw "Invalid prepared image: $name" }
    $references["candidate-$name"]=$plan.images[$name]
}
if ($plan.images.postgresBase) {
    if ($plan.images.postgresBase -notmatch '^sha256:[a-f0-9]{64}$') { throw 'Invalid prepared PostgreSQL base identity.' }
    $references['candidate-postgresBase']=$plan.images.postgresBase
}
if ($plan.images.ontology) {
    if ($plan.images.ontology -notmatch '^sha256:[a-f0-9]{64}$') { throw 'Invalid prepared ontology identity.' }
    $references['candidate-ontology']=$plan.images.ontology
}
# The first Temporal database startup executes this base directly.
$pgBase=@(git -C $root show "$($plan.revision):postgres/extensions.lock" |
    Where-Object { $_ -match '^postgres_base=' } |
    ForEach-Object { $_ -replace '^postgres_base=','' })
if ($pgBase.Count -ne 1 -or $pgBase[0] -notmatch '^postgres:18-bookworm@sha256:[a-f0-9]{64}$') { throw 'Prepared PostgreSQL base not identifiable.' }
$references['POSTGRES_BASE']=$pgBase[0]
# Raw sources that never execute in a new installation remain fully inventoried.
$buildOnly=if ($plan.images.postgresBase -and $plan.images.ontology) {@('POSTGRES_BASE','GO_BUILD_IMAGE','MANAGEMENT_BASE_IMAGE','COOLIFY_IMAGE','JAVA_IMAGE')} else {@()}
if ($plan.runtimeLock) {
    $providers=Get-PreparedProviderReferences $plan
    foreach ($name in $providers.Keys) { $references[$name]=$providers[$name] }
    $buildOnly=Get-DesktopBuildOnlyRoles
}
if (-not $ReportRoot) { $ReportRoot=Join-Path (Split-Path -Parent $planPath) 'security' }
$null=New-Item -ItemType Directory -Force -Path $ReportRoot
$ReportRoot=(Resolve-Path -LiteralPath $ReportRoot).Path
for ($p=Get-Item -LiteralPath $ReportRoot; $p; $p=$p.Parent) {
    if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Security report path contains a reparse point.' }
}
$directory=Join-Path $ReportRoot ([datetimeoffset]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')+'-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $directory
Write-Host "Security evidence: $directory"
$version=(docker scout version | Out-String).Trim()
if (-not $version) { throw 'Docker Scout version unavailable.' }
$version | Set-Content -LiteralPath (Join-Path $directory 'scout-version.txt') -Encoding utf8
function Invoke-ScoutEvidence {
    param([string[]]$Arguments,[string]$LogPath)
    # Scout uses exit code 2 to signal findings when --exit-code is supplied.
    $PSNativeCommandUseErrorActionPreference=$false
    docker scout @Arguments 2>&1 | Out-File -LiteralPath $LogPath -Encoding utf8
    return $LASTEXITCODE
}
$results=@(foreach ($name in $references.Keys) {
    $reference=[string]$references[$name]
    $entry=[ordered]@{name=$name;reference=$reference;imageId=$null;role=if ($name -in $buildOnly) {'build-source'} else {'runtime'};state='error';reports=@{}}
    try {
        $id=Get-LocalInfrastructureImageId $reference
        $entry.imageId=$id
        $target="local://$id"
        $fixable=Join-Path $directory "$name.fixable.txt"
        $all=Join-Path $directory "$name.cves.sarif.json"
        $sbom=Join-Path $directory "$name.spdx.json"
        $fixCode=Invoke-ScoutEvidence -Arguments @('cves','--details','--locations','--only-severity','critical,high','--only-fixed','--exit-code',$target) -LogPath $fixable
        $allCode=Invoke-ScoutEvidence -Arguments @('cves','--format','sarif','--output',$all,$target) -LogPath (Join-Path $directory "$name.cves.log")
        $sbomCode=Invoke-ScoutEvidence -Arguments @('sbom','--format','spdx','--output',$sbom,$target) -LogPath (Join-Path $directory "$name.sbom.log")
        $entry.fixableExitCode=$fixCode
        if ($fixCode -notin @(0,2) -or $allCode -ne 0 -or $sbomCode -ne 0) { throw 'Scout invocation failed; see retained logs.' }
        $sarif=Get-Content -LiteralPath $all -Raw | ConvertFrom-Json -AsHashtable
        $inventory=Get-Content -LiteralPath $sbom -Raw | ConvertFrom-Json -AsHashtable
        if (-not $sarif.runs -or $inventory.spdxVersion -notmatch '^SPDX-' -or -not $inventory.packages) { throw 'Incomplete scanner evidence.' }
        if ((Get-LocalInfrastructureImageId $reference) -ne $id) { throw 'Local image identity changed during assessment.' }
        foreach ($file in @($fixable,$all,$sbom)) {
            $entry.reports[[IO.Path]::GetFileName($file)]=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
        }
        $entry.state=if ($fixCode -eq 2) { 'fixable-critical-high' } else { 'no-fixable-critical-high-reported' }
    } catch {
        $entry.error=$_.Exception.Message
    }
    [pscustomobject]$entry
})
$blocked=@($results | Where-Object { $_.state -eq 'error' -or ($_.role -eq 'runtime' -and $_.state -ne 'no-fixable-critical-high-reported') })
$summary=[ordered]@{
    schemaVersion=1;revision=$plan.revision;preparedPlanHash=(Get-FileHash -LiteralPath $planPath -Algorithm SHA256).Hash
    lockHash=$plan.lockHash;assessedAt=[datetimeoffset]::UtcNow.ToString('o')
    scope='Prepared runtime and upstream source images; build-source findings require separate review and are not a runtime pass.'
    missingPreparedOntology=(-not [bool]$plan.images.ontology);missingPreparedPostgresBase=(-not [bool]$plan.images.postgresBase);missingPreparedProviders=(-not [bool]$plan.runtimeLock)
    state=if ($blocked.Count -or -not $plan.runtimeLock -or -not $plan.images.postgresBase -or -not $plan.images.ontology) { 'blocked' } else { 'scan-complete-review-required' }
    images=$results
}
$summary | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $directory 'summary.json') -Encoding utf8
$results | Select-Object name,imageId,state | Format-Table -AutoSize | Out-Host
if ($summary.state -eq 'blocked') { throw "Security assessment blocked for $($blocked.Count) image(s); see $directory." }
Write-Host 'No fixable critical/high findings reported for assessed runtime images; build-source findings remain visible. Residual CVEs, licences, provenance, execution authority and complete runtime coverage still require review.'
