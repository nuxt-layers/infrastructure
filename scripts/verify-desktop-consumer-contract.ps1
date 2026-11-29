#Requires -Version 7
# Offline validation only; no credentials, provider calls or Docker changes.
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$manifest=Join-Path $root 'desktop/contracts/infrastructure-consumer.json'
$schema=Join-Path $root 'desktop/contracts/infrastructure-consumer.schema.json'
if (-not (Test-Json -LiteralPath $manifest -SchemaFile $schema)) { throw 'Consumer manifest schema validation failed.' }
$m=Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json -AsHashtable
function Assert-RepoFile([string]$Relative) {
    if ($Relative -notmatch '^[a-zA-Z0-9_./-]+$' -or $Relative.StartsWith('/') -or '..' -in ($Relative -split '/')) { throw 'Unsafe repository reference.' }
    $path=Join-Path $root $Relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing contract reference: $Relative" }
}
Assert-RepoFile $m.authority
Assert-RepoFile $m.acceptanceRegister
$register=Get-Content -LiteralPath (Join-Path $root $m.acceptanceRegister) -Raw | ConvertFrom-Json -AsHashtable
if ($register.schemaVersion -ne 1 -or $register.scope -ne $m.environment) { throw 'Acceptance register version or scope mismatch.' }
$gateIds=@($register.gates.id)
if (-not $gateIds.Count -or @($gateIds | Sort-Object -Unique).Count -ne $gateIds.Count) { throw 'Missing or duplicate acceptance gate IDs.' }
foreach ($g in $register.gates) {
    if (-not $g.id -or -not $g.owner -or -not $g.criterion -or -not $g.procedure -or $g.milestone -notin @('infrastructure-development','artefact-integration','application-composition') -or $g.state -cne $(if ($g.milestone -eq 'infrastructure-development') {'required-before-milestone'} else {'deferred'})) { throw 'Invalid acceptance gate.' }
}
$ids=@($m.resources.id)
if (@($ids | Sort-Object -Unique).Count -ne $ids.Count) { throw 'Duplicate resource IDs.' }
foreach ($r in $m.resources) {
    foreach ($g in $r.acceptance) { if ($g -notin $gateIds) { throw "Unresolved acceptance gate: $g" } }
    if ($r.provision) { Assert-RepoFile $r.provision.script }
    if ($r.connection) {
        Assert-RepoFile $r.connection.schema
        if ($r.connection.schema -in $m.superseded) { throw 'Active resource references superseded schema.' }
    }
}
foreach ($r in $m.superseded) { Assert-RepoFile $r }
foreach ($key in $m.operations.Keys) { if ($key -ne 'maintenanceEvidence') { Assert-RepoFile $m.operations[$key] } }
Write-Host "PASS: consumer manifest v1, $($ids.Count) resource descriptors, $($gateIds.Count) acceptance gates and repository references validated."
