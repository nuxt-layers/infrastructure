#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PreparedPlan,
    [string]$ReportRoot,
    [string]$ResumeAssessment,
    [string]$ReuseAssessment,
    [ValidateRange(60,3600)][int]$ScannerTimeoutSeconds=600
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
Assert-DesktopInfrastructureEngine
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$planPath=(Resolve-Path -LiteralPath $PreparedPlan).Path
$plan=Get-Content -Raw -LiteralPath $planPath | ConvertFrom-Json -AsHashtable
if ((git -C $root rev-parse HEAD).Trim() -cne $plan.revision -or @(git -C $root status --porcelain).Count) { throw 'Assess the exact prepared revision from a clean checkout.' }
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
$planHash=(Get-FileHash -LiteralPath $planPath -Algorithm SHA256).Hash
$version=(docker scout version | Out-String).Trim()
if (-not $version) { throw 'Docker Scout version unavailable.' }
if ($ReuseAssessment -and $ResumeAssessment) { throw 'Choose one evidence reuse mode.' }
$reused=$null
$reuseDirectory=$null
if ($ReuseAssessment) {
    $reusePath=(Resolve-Path -LiteralPath $ReuseAssessment).Path
    $reuseDirectory=Split-Path -Parent $reusePath
    $oldGeneration=Split-Path -Parent (Split-Path -Parent $reuseDirectory)
    $oldPlanPath=Join-Path $oldGeneration 'prepared.json'
    $oldPlan=Get-Content -LiteralPath $oldPlanPath -Raw | ConvertFrom-Json -AsHashtable
    $oldSummary=Get-Content -LiteralPath $reusePath -Raw | ConvertFrom-Json -AsHashtable
    $oldSession=Get-Content -LiteralPath (Join-Path $reuseDirectory 'session.json') -Raw | ConvertFrom-Json -AsHashtable
    $oldStarted=[datetimeoffset]::Parse([string]$oldSummary.startedAt)
    $oldEnded=[datetimeoffset]::Parse([string]$oldSummary.assessedAt)
    if ([IO.Path]::GetFileName($reusePath) -cne 'summary.json' -or -not (Test-InfrastructurePathWithin $oldGeneration (Join-Path (Get-DesktopInfrastructureRoot) 'dependencies')) -or $oldSummary.schemaVersion -ne 1 -or $oldPlan.schemaVersion -ne 1 -or $oldSummary.revision -cne $oldPlan.revision -or $oldSummary.preparedPlanHash -ne (Get-FileHash -LiteralPath $oldPlanPath -Algorithm SHA256).Hash -or $oldSession.planHash -ne $oldSummary.preparedPlanHash -or $oldSummary.lockHash -ne $oldPlan.lockHash -or $oldPlan.lockHash -ne $plan.lockHash -or $oldSession.startedAt -cne $oldSummary.startedAt -or $oldStarted -gt $oldEnded -or $oldEnded -gt [datetimeoffset]::UtcNow.AddMinutes(1)) { throw 'Prior assessment evidence does not match its original plan and source lock.' }
    foreach ($path in @($reuseDirectory,$oldGeneration)) { for ($parent=Get-Item -LiteralPath $path; $parent; $parent=$parent.Parent) { if ($parent.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Prior assessment contains a reparse point.' } } }
    if ($oldStarted -lt [datetimeoffset]::UtcNow.AddHours(-24) -or $oldSession.scoutVersion -cne $version) { Write-Warning 'Prior assessment expired or scanner changed; reassessing existing images without rebuilding.' }
    else { $reused=$oldSummary }
}
if ($ResumeAssessment) {
    $directory=(Resolve-Path -LiteralPath $ResumeAssessment).Path
    if (-not (Test-InfrastructurePathWithin $directory $ReportRoot) -or $directory -eq $ReportRoot -or (Test-Path -LiteralPath (Join-Path $directory 'summary.json'))) {
        throw 'Resume only an incomplete assessment under its original report root.'
    }
} else {
    $directory=Join-Path $ReportRoot ([datetimeoffset]::UtcNow.ToString('yyyyMMddTHHmmssfffZ')+'-'+[guid]::NewGuid().ToString('N'))
    $null=New-Item -ItemType Directory -Path $directory
}
for ($p=Get-Item -LiteralPath $directory; $p; $p=$p.Parent) {
    if ($p.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Security assessment path contains a reparse point.' }
}
$guard=[IO.File]::Open((Join-Path $directory 'assessment.lock'),'OpenOrCreate','ReadWrite','None')
try {
$sessionPath=Join-Path $directory 'session.json'
if ($ResumeAssessment) {
    $session=Get-Content -LiteralPath $sessionPath -Raw | ConvertFrom-Json -AsHashtable
    $started=[datetimeoffset]::Parse([string]$session.startedAt)
    if ($session.planHash -ne $planHash -or $session.scoutVersion -cne $version -or $started -gt [datetimeoffset]::UtcNow -or $started -lt [datetimeoffset]::UtcNow.AddHours(-24)) {
        throw 'Interrupted assessment does not match the current plan, scanner or freshness window.'
    }
} else {
    $session=@{planHash=$planHash;scoutVersion=$version;startedAt=if ($reused) { $reused.startedAt } else { [datetimeoffset]::UtcNow.ToString('o') }}
    if ($reused) { $session.reusedFrom=$reusePath; $session.reusedSummaryHash=(Get-FileHash -LiteralPath $reusePath -Algorithm SHA256).Hash }
    $session | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $sessionPath -Encoding utf8
    $version | Set-Content -LiteralPath (Join-Path $directory 'scout-version.txt') -Encoding utf8
}
Write-Host "Security evidence: $directory"
function Invoke-ScoutEvidence {
    param([string[]]$Arguments,[string]$LogPath)
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=(Get-Command docker -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
    $start.UseShellExecute=$false
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    $start.ArgumentList.Add('scout')
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
    $process=[Diagnostics.Process]::new()
    $process.StartInfo=$start
    $clock=[Diagnostics.Stopwatch]::StartNew()
    Write-Host "  $($Arguments[0]): $([IO.Path]::GetFileName($LogPath))"
    $launched=$false
    $stdout=$null; $stderr=$null
    try {
        if (-not $process.Start()) { throw 'Cannot launch Docker Scout.' }
        $launched=$true
        $stdout=$process.StandardOutput.ReadToEndAsync()
        $stderr=$process.StandardError.ReadToEndAsync()
        while (-not $process.WaitForExit(5000)) {
            if ($clock.Elapsed.TotalSeconds -ge $ScannerTimeoutSeconds) { throw "Scanner exceeded $ScannerTimeoutSeconds seconds." }
            if ([int]$clock.Elapsed.TotalSeconds % 15 -lt 5) { Write-Host "    scanning ($([int]$clock.Elapsed.TotalSeconds)s elapsed)" }
        }
        Write-Host "    exit $($process.ExitCode) in $([math]::Round($clock.Elapsed.TotalSeconds,1))s"
        return $process.ExitCode
    } finally {
        if ($launched -and -not $process.HasExited) { $process.Kill($true); $process.WaitForExit() }
        if ($stdout -and $stderr) {
            ($stdout.GetAwaiter().GetResult()+"`n"+$stderr.GetAwaiter().GetResult()) | Set-Content -LiteralPath $LogPath -Encoding utf8
        }
        $process.Dispose()
    }
}
$index=0
$results=@(foreach ($name in $references.Keys) {
    $index++
    Write-Host "[$index/$($references.Count)] $name"
    $reference=[string]$references[$name]
    $entry=[ordered]@{name=$name;reference=$reference;imageId=$null;role=if ($name -in $buildOnly) {'build-source'} else {'runtime'};state='error';reports=@{}}
    try {
        $id=Get-LocalInfrastructureImageId $reference
        $entry.imageId=$id
        $checkpoint=Join-Path $directory "$name.result.json"
        if ($ResumeAssessment -and $name -cne 'candidate-coolify' -and (Test-Path -LiteralPath $checkpoint)) {
            $previous=Get-Content -LiteralPath $checkpoint -Raw | ConvertFrom-Json -AsHashtable
            $valid=$previous.name -ceq $name -and $previous.reference -ceq $reference -and $previous.imageId -ceq $id -and $previous.role -ceq $entry.role -and $previous.state -in @('no-fixable-critical-high-reported','fixable-critical-high') -and $previous.fixableExitCode -in @(0,2) -and $previous.state -eq $(if ($previous.fixableExitCode -eq 2) {'fixable-critical-high'} else {'no-fixable-critical-high-reported'})
            foreach ($file in @("$name.fixable.txt","$name.cves.sarif.json","$name.spdx.json")) {
                $report=Join-Path $directory $file
                if (-not (Test-Path -LiteralPath $report -PathType Leaf) -or $previous.reports[$file] -ne (Get-FileHash -LiteralPath $report -Algorithm SHA256).Hash) { $valid=$false }
            }
            if ($valid) {
                Write-Host "  validated checkpoint: $($previous.state)"
                [pscustomobject]$previous
                continue
            }
            throw "Checkpoint evidence differs for $name; start a fresh assessment."
        }
        if ($reused) {
            $matches=@($reused.images | Where-Object { $_.name -ceq $name -and $_.reference -ceq $reference -and $_.imageId -ceq $id -and $_.role -ceq $entry.role })
            if ($matches.Count -eq 1) {
                $previous=$matches[0]
                $valid=($previous.state -ceq 'no-fixable-critical-high-reported' -and $previous.fixableExitCode -eq 0 -and $previous.effectiveFixableExitCode -eq 0) -or
                    ($previous.role -ceq 'build-source' -and $previous.state -ceq 'fixable-critical-high' -and $previous.fixableExitCode -eq 2) -or
                    ($previous.name -ceq 'candidate-coolify' -and $previous.role -ceq 'runtime' -and $previous.state -ceq 'reviewed-not-affected' -and $previous.fixableExitCode -eq 2 -and $previous.effectiveFixableExitCode -eq 0)
                if ($valid) {
                    $suffixes=@('fixable.txt','cves.sarif.json','spdx.json')
                    if ($previous.state -ceq 'reviewed-not-affected') { $suffixes+=@('openvex.json','effective-fixable.txt') }
                    foreach ($suffix in $suffixes) {
                        $file="$name.$suffix"
                        $from=Join-Path $reuseDirectory $file
                        if ($previous.reports[$file] -notmatch '^[a-fA-F0-9]{64}$' -or $previous.reports[$file] -ne (Get-FileHash -LiteralPath $from -Algorithm SHA256).Hash) { throw "Prior security evidence differs: $file" }
                        $to=Join-Path $directory $file
                        Copy-Item -LiteralPath $from -Destination $to
                        if ($previous.reports[$file] -ne (Get-FileHash -LiteralPath $to -Algorithm SHA256).Hash) { throw "Copied security evidence differs: $file" }
                    }
                    if ($previous.state -ceq 'reviewed-not-affected') { Assert-CloudflaredApplicabilityEvidence $previous $directory }
                    $previous.reusedFrom=$reusePath
                    $previous | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath "$checkpoint.next" -Encoding utf8
                    [IO.File]::Move("$checkpoint.next",$checkpoint,$true)
                    Write-Host "  reused exact-image evidence: $($previous.state)"
                    [pscustomobject]$previous
                    continue
                }
            }
        }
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
        $entry.effectiveFixableExitCode=$fixCode
        if ($fixCode -eq 2 -and $name -ceq 'candidate-coolify' -and $entry.role -ceq 'runtime') {
            $approval=Get-DesktopCloudflaredDecision
            $finding=Get-CloudflaredRawFinding $id $fixable $approval.policy
            if ($finding) {
                $evidence=Get-CloudflaredBinaryEvidence $id $finding.platform $approval.policy
                if (-not $evidence.manifestDigest.Substring(7).StartsWith($finding.digestPrefix,[StringComparison]::Ordinal)) { throw 'Scanner platform digest differs.' }
                $timestampUnixMs=[datetimeoffset]::UtcNow.ToUnixTimeMilliseconds()
                $timestamp=[datetimeoffset]::FromUnixTimeMilliseconds($timestampUnixMs).ToString('o')
                $vexPath=Join-Path $directory "$name.openvex.json"
                New-CloudflaredVexDocument $approval.policy $evidence $timestamp | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $vexPath -Encoding utf8
                $effective=Join-Path $directory "$name.effective-fixable.txt"
                $tag="nuxt-layers/desktop-coolify:clean-$($plan.revision)"
                if ((Get-LocalInfrastructureImageId $tag) -cne $id) { throw 'Prepared Coolify tag differs.' }
                $effectiveCode=Invoke-ScoutEvidence -Arguments @('cves','--details','--locations','--only-severity','critical,high','--only-fixed','--exit-code','--platform',$finding.platform,'--vex-location',$vexPath,'--vex-author',$approval.policy.author,'--only-vex-affected',"local://$tag") -LogPath $effective
                if ($effectiveCode -notin @(0,2) -or (Get-LocalInfrastructureImageId $tag) -cne $id) { throw 'VEX-aware Scout invocation failed or prepared image changed.' }
                foreach ($file in @($vexPath,$effective)) {
                    $entry.reports[[IO.Path]::GetFileName($file)]=(Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
                }
                $entry.applicability=$evidence
                $entry.applicability.policyHash=$approval.hash
                $entry.applicability.timestampUnixMs=$timestampUnixMs
                $entry.effectiveFixableExitCode=$effectiveCode
                if ($effectiveCode -eq 0) { $entry.state='reviewed-not-affected' }
            }
        }
    } catch {
        $entry.state='error'
        $entry.error=$_.Exception.Message
    }
    if ($entry.state -ne 'error') {
        $entry | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath "$checkpoint.next" -Encoding utf8
        [IO.File]::Move("$checkpoint.next",$checkpoint,$true)
    }
    Write-Host "  result: $($entry.state)"
    [pscustomobject]$entry
})
$blocked=@($results | Where-Object { $_.state -eq 'error' -or ($_.role -eq 'runtime' -and $_.state -notin @('no-fixable-critical-high-reported','reviewed-not-affected')) })
$summary=[ordered]@{
    schemaVersion=1;revision=$plan.revision;preparedPlanHash=(Get-FileHash -LiteralPath $planPath -Algorithm SHA256).Hash
    lockHash=$plan.lockHash;startedAt=$session.startedAt;assessedAt=[datetimeoffset]::UtcNow.ToString('o')
    scope='Prepared runtime and upstream source images; build-source findings require separate review and are not a runtime pass.'
    missingPreparedOntology=(-not [bool]$plan.images.ontology);missingPreparedPostgresBase=(-not [bool]$plan.images.postgresBase);missingPreparedProviders=(-not [bool]$plan.runtimeLock)
    state=if ($blocked.Count -or -not $plan.runtimeLock -or -not $plan.images.postgresBase -or -not $plan.images.ontology) { 'blocked' } else { 'scan-complete-review-required' }
    images=$results
    reusedAssessment=if ($reused) { $reusePath } else { $null }
}
$summary | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $directory 'summary.json') -Encoding utf8
Write-Host "Assessment revision: $($plan.revision)"
$results | Select-Object name,role,imageId,state | Format-Table -AutoSize | Out-Host
$runtime=@($results | Where-Object role -eq 'runtime')
$buildSources=@($results | Where-Object role -eq 'build-source')
Write-Host "Runtime references: $($runtime.Count); build-source references: $($buildSources.Count). Build-source findings require separate review."
if ($summary.state -eq 'blocked') {
    $blocked | Select-Object name,role,state | Format-Table -AutoSize | Out-Host
    throw "Security assessment blocked for $($blocked.Count) image(s) at $($plan.revision); see $directory."
}
Write-Host 'No unresolved fixable critical/high findings in assessed runtime images; original findings and any approved applicability evidence remain visible. Build-source findings, residual CVEs, licences, provenance, execution authority and complete runtime coverage still require review.'
} finally { $guard.Dispose() }
