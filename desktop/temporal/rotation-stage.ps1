#Requires -Version 7
# Pure staging shared by the operator rotation and disposable fixture. No Docker calls.
function New-DesktopTemporalRotationStage {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Directory,[Parameter(Mandatory)][string]$StageDirectory,[ValidateSet('Leaves','Authority')][string]$Scope='Leaves')
    $dir=$Directory
    $stage=$StageDirectory
    if (-not (Test-Path -LiteralPath $stage -PathType Container) -or @(Get-ChildItem -LiteralPath $stage -Force).Count) { throw 'Rotation stage must be an existing empty directory.' }
    if ($Scope -eq 'Authority') {
        New-DesktopTemporalAuthority $stage
    } else {
        foreach ($folder in @('authority','public','server','operator','consumers')) { $null=New-Item -ItemType Directory -Path (Join-Path $stage $folder) }
        Copy-Item -LiteralPath (Join-Path $dir 'authority/ca.crt'),(Join-Path $dir 'authority/ca.key'),(Join-Path $dir 'authority/jwt.crt'),(Join-Path $dir 'authority/jwt.key') -Destination (Join-Path $stage 'authority')
        Copy-Item -LiteralPath (Join-Path $dir 'public/jwks.json') -Destination (Join-Path $stage 'public')
        foreach ($folder in @('server','operator')) { Copy-Item -LiteralPath (Join-Path $stage 'authority/ca.crt') -Destination (Join-Path $stage "$folder/ca.crt") }
        New-DesktopTemporalLeaf (Join-Path $stage 'authority') 'temporal' (Join-Path $stage 'server') 'internode' $true $true
        New-DesktopTemporalLeaf (Join-Path $stage 'authority') 'temporal' (Join-Path $stage 'server') 'frontend' $true $false
        New-DesktopTemporalLeaf (Join-Path $stage 'authority') 'desktop-operator' (Join-Path $stage 'operator') 'client' $false $true
    }
    if (Test-Path -LiteralPath (Join-Path $dir 'ui-client')) {
        $client=Join-Path $stage 'ui-client'
        $gateway=Join-Path $stage 'ui-gateway'
        $null=New-Item -ItemType Directory -Path $client,$gateway
        Copy-Item -LiteralPath (Join-Path $stage 'authority/ca.crt') -Destination (Join-Path $client 'ca.crt')
        New-DesktopTemporalLeaf (Join-Path $stage 'authority') 'desktop-ui-reader' $client 'client' $false $true
        Write-DesktopTemporalUiRoute (Join-Path $stage 'authority') $gateway
    }
    foreach ($folder in Get-ChildItem -LiteralPath (Join-Path $dir 'consumers') -Directory) {
        if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Unexpected consumer directory.' }
        $m=Get-Content -LiteralPath (Join-Path $folder.FullName 'connection.json') -Raw | ConvertFrom-Json
        if ($m.owner -notmatch '^[a-z][a-z0-9-]{1,29}[a-z0-9]$' -or $m.role -notin @('Reader','Writer','Worker') -or $m.namespace -cne "nl-$($m.owner)" -or $folder.Name -cne "$($m.owner)-$($m.role.ToLowerInvariant())") { throw 'Unexpected consumer manifest.' }
        $dest=Join-Path $stage "consumers/$($folder.Name)"
        $null=New-Item -ItemType Directory -Path $dest
        Copy-Item -LiteralPath (Join-Path $folder.FullName 'connection.json') -Destination $dest
        Copy-Item -LiteralPath (Join-Path $stage 'authority/ca.crt') -Destination (Join-Path $dest 'ca.crt')
        New-DesktopTemporalLeaf (Join-Path $stage 'authority') $folder.Name $dest 'client' $false $true
        $namespace=$m.namespace
        $permissions=switch ($m.role) {
            'Reader' { @("${namespace}:read") }
            'Writer' { @("${namespace}:write") }
            'Worker' { @("${namespace}:write","${namespace}:worker") }
        }
        Write-DesktopPrivateText (Join-Path $dest 'token.jwt') (New-DesktopTemporalToken (Join-Path $stage 'authority') $folder.Name $permissions 60)
    }
}
