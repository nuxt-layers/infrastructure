#Requires -Version 7
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ImageLock,
    [Parameter(Mandatory)][string]$Generation,
    [Parameter(Mandatory)][ValidatePattern('^[a-f0-9]{40}$')][string]$Revision
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'infrastructure-lifecycle.ps1')
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
. (Join-Path $PSScriptRoot 'desktop-preparation-checkpoint.ps1')
Assert-DesktopInfrastructureEngine
$source=Get-Content -Raw -LiteralPath $ImageLock | ConvertFrom-Json -AsHashtable
$runtime=[ordered]@{}
foreach ($key in $source.Keys) { $runtime[$key]=$source[$key] }
$path=Join-Path $Generation 'runtime-images.lock.json'
$existing=if (Test-Path -LiteralPath $path) { Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable } else { $null }
$context=Join-Path $PSScriptRoot '../desktop/security'
foreach ($role in (Get-DesktopPatchedProviders).Keys) {
    $kind=(Get-DesktopPatchedProviders)[$role]
    $base=$source[$role]
    if ($base -notmatch '@sha256:[a-f0-9]{64}$') { throw "Immutable provider build source required: $role" }
    $user=(docker image inspect --format '{{.Config.User}}' $base | Out-String).Trim()
    if (-not $user) { $user='0' }
    if ($user -notmatch '^[a-zA-Z0-9_.-]+(:[a-zA-Z0-9_.-]+)?$') { throw 'Unsupported upstream runtime identity.' }
    $tag="nuxt-layers/desktop-provider-$($role.ToLowerInvariant().Replace('_','-')):clean-$Revision"
    $arguments=@('build','--progress=plain','--no-cache','--sbom=true','--provenance=mode=min','--metadata-file',(Join-Path $Generation "provider-$role.build.json"),
        '--build-arg',"PROVIDER_BASE=$base",'--label',"org.nuxt-layers.desktop.provider=$role",'--label',"org.nuxt-layers.desktop.source=$base",'-f',(Join-Path $context "Dockerfile.$kind"),'-t',$tag)
    if ($kind -in @('alpine','debian','amazon','gosu','docker-cli','pgadmin','temporal-ui','valkey-admin')) { $arguments+=@('--build-arg',"RUNTIME_USER=$user") }
    if ($kind -in @('gosu','coredns','docker-cli','temporal-ui')) { $arguments+=@('--build-arg',"GO_IMAGE=$($source.GO_BUILD_IMAGE)") }
    Invoke-DesktopCandidateBuild -CandidateName "provider-$role" -CandidateTag $tag -GenerationDirectory $Generation -Build { docker @arguments $context | Out-Host }
    $runtime[$role]=Get-LocalInfrastructureImageId $tag
    Assert-DesktopRuntimeImage $runtime[$role] $role
}
if ($existing) {
    if ($existing.Count -ne $runtime.Count) { throw 'Existing prepared provider lock differs.' }
    foreach ($key in $runtime.Keys) { if ($runtime[$key] -cne $existing[$key]) { throw "Existing prepared provider lock differs: $key" } }
} else {
    $runtime | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath "$path.next" -Encoding utf8
    [IO.File]::Move("$path.next",$path)
}
return $path
