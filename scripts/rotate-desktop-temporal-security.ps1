#Requires -Version 7
[CmdletBinding()]
param([ValidateSet('Leaves','Authority')][string]$Scope='Leaves',
      [switch]$AcceptTemporalRestart,[switch]$AcceptTrustChange)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptTemporalRestart -or ($Scope -eq 'Authority' -and -not $AcceptTrustChange)) { throw 'Explicit Temporal downtime and, for authority rotation, consumer trust-change approval required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or $env:COMPOSE_FILE -or $env:COMPOSE_PROJECT_NAME -or $env:COMPOSE_PROFILES -or $env:LOCAL_CONFIG_DIR -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Unmodified Docker Desktop Linux context required.' }
# JWT bind mounts are immutable for a worker lifetime. Remove the scoped
# worker before replacing signing keys; restart only after successful rotation.
if (@(docker ps -aq --filter 'label=nuxt-layers.scope=desktop-temporal-maintenance').Count) { throw 'Remove the Desktop Temporal maintenance container before rotation, then rerun start-desktop-token-maintenance.ps1 after successful rotation.' }
. (Join-Path $PSScriptRoot '../desktop/temporal/credentials.ps1')
$development=Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
$dir=Join-Path $development 'temporal-security'
if (-not (Test-Path (Join-Path $dir 'enabled'))) { throw 'Authenticated Temporal not provisioned.' }
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$guard=[IO.File]::Open((Join-Path $development 'temporal-security.lock'),'OpenOrCreate','ReadWrite','None')
$consumerGuard=$null
$operatorGuard=$null
try {
    $consumerGuard=[IO.File]::Open((Join-Path $dir 'consumers.lock'),'OpenOrCreate','ReadWrite','None')
    $operatorGuard=[IO.File]::Open((Join-Path $dir 'operator.lock'),'OpenOrCreate','ReadWrite','None')
    $marker=Join-Path $dir 'rotation-pending.json'
    if (Test-Path $marker) { throw 'Previous rotation is incomplete; preserve and reconcile before another rotation.' }
    $id=[guid]::NewGuid().ToString('N')
    $stage=Join-Path $development "temporal-rotation-$id"
    $previous=Join-Path $development "temporal-previous-$id"
    $null=New-Item -ItemType Directory -Path $stage,$previous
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
    $compose=@('compose','--project-name','nuxt-layers-development','--env-file',(Join-Path $development 'development.env'),'-f',(Join-Path $root 'hosting/compose.local.yaml'))
    if (Test-Path (Join-Path $development 'backrest/enabled')) { $compose+=@('-f',(Join-Path $root 'desktop/compose.backup.yaml')) }
    $compose+=@('-f',(Join-Path $root 'desktop/compose.temporal-security.yaml'))
    $state=@{scope=$Scope;rotationId=$id;previous=$previous;stage=$stage;requestedAt=[datetime]::UtcNow.ToString('o')}
    $state | ConvertTo-Json | Set-Content -LiteralPath $marker -Encoding utf8
    docker @compose stop temporal jwks
    foreach ($folder in @('authority','public','server','operator','consumers')) {
        Copy-Item -LiteralPath (Join-Path $dir $folder) -Destination (Join-Path $previous $folder) -Recurse
        # Update in place: Windows lock files remain outside the mounted subdirectories.
        foreach ($file in Get-ChildItem -LiteralPath (Join-Path $stage $folder) -File -Recurse) {
            $relative=[IO.Path]::GetRelativePath($stage,$file.FullName)
            $target=Join-Path $dir $relative
            Copy-Item -LiteralPath $file.FullName -Destination "$target.next"
            [IO.File]::Move("$target.next",$target,$true)
        }
    }
    docker @compose up -d --no-deps --force-recreate --wait jwks
    docker @compose up -d --no-deps --force-recreate temporal
    # Release the operator lock before invoking the existing authenticated probe.
    $operatorGuard.Dispose();$operatorGuard=$null
    & (Join-Path $PSScriptRoot 'invoke-desktop-temporal-admin.ps1') -Namespace default -Operation Ensure
    Remove-Item -LiteralPath $marker -Force
    Remove-Item -LiteralPath $stage -Recurse -Force
    Write-Host "Temporal $Scope rotation applied and default namespace observed. Reconnect consumers using their updated certificate, CA and token files."
    Write-Host "Prior credentials retained under $previous for controlled recovery. Securely retire after acceptance."
} finally {
    if ($operatorGuard) { $operatorGuard.Dispose() }
    if ($consumerGuard) { $consumerGuard.Dispose() }
    $guard.Dispose()
}
