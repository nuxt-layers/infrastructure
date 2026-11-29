#Requires -Version 7
# Offline catalogue and referenced manifest validation; no provider or secret access.
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$catalogue = Join-Path $root 'infrastructure.json'
$schema = Join-Path $root 'infrastructure.schema.json'
if (-not (Test-Json -LiteralPath $catalogue -SchemaFile $schema)) { throw 'Infrastructure catalogue schema validation failed.' }
$c = Get-Content -LiteralPath $catalogue -Raw | ConvertFrom-Json -AsHashtable
function Resolve-RepoFile([string]$Relative) {
    if ($Relative -notmatch '^[a-zA-Z0-9_./-]+$' -or $Relative.StartsWith('/') -or '..' -in ($Relative -split '/')) { throw 'Unsafe repository reference.' }
    $path = Join-Path $root $Relative
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Missing catalogue reference: $Relative" }
    return $path
}
$null = Resolve-RepoFile $c.authority
$ids = @($c.environments.id)
if (@($ids | Sort-Object -Unique).Count -ne $ids.Count) { throw 'Duplicate environment IDs.' }
foreach ($e in $c.environments) {
    if ($e.status -eq 'not-catalogued') { continue }
    $manifest = Resolve-RepoFile $e.manifest
    $manifestSchema = Resolve-RepoFile $e.schema
    $null = Resolve-RepoFile $e.acceptanceRegister
    $null = Resolve-RepoFile $e.verifier
    if (-not (Test-Json -LiteralPath $manifest -SchemaFile $manifestSchema)) { throw "Invalid environment manifest: $($e.id)" }
    $m = Get-Content -LiteralPath $manifest -Raw | ConvertFrom-Json -AsHashtable
    if ($m.environment -cne $e.id -or $m.authority -cne $c.authority -or $m.architecture -cne $c.architecture -or $m.acceptanceRegister -cne $e.acceptanceRegister) { throw 'Environment manifest authority or identity mismatch.' }
    # Invoke only the reviewed repository-local verifier, never arbitrary catalogue code.
    if ($e.id -cne 'docker-desktop-development' -or $e.verifier -cne 'scripts/verify-desktop-consumer-contract.ps1') { throw 'Unreviewed environment verifier; extend the explicit allowlist.' }
    & (Join-Path $PSScriptRoot 'verify-desktop-consumer-contract.ps1')
}
Write-Host 'PASS: infrastructure catalogue and declared environment contracts validated offline.'
