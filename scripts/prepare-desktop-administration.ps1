#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$SupportDirectory,
      [Parameter(Mandatory)][System.Collections.IDictionary]$ImageLock)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
foreach ($name in @('PGADMIN_IMAGE','VALKEY_ADMIN_IMAGE','TEMPORAL_UI_IMAGE','TRAEFIK_IMAGE','SEAWEFS_IMAGE')) {
    Assert-DesktopRuntimeImage $ImageLock[$name] $name
    docker image inspect $ImageLock[$name] --format '{{.Id}}' | Out-Null
}
$dir=Join-Path $SupportDirectory 'administration'
$gate=Join-Path $dir 'gate'
$ready=Join-Path $dir 'profile.json'
if (-not (Test-Path -LiteralPath $dir)) {
    $null=New-Item -ItemType Directory -Path $dir
    $sid=[Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    icacls $dir /inheritance:r /grant:r "*${sid}:(OI)(CI)F" '*S-1-5-18:(OI)(CI)F' | Out-Null
    $null=New-Item -ItemType Directory -Path $gate
    $password=[Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
    $pgPassword=[Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
    # Use PHP bcrypt from the already prepared and assessed Coolify runtime.
    # Send the secret only via stdin, never via arguments, environment or logs.
    $image=(docker image inspect nuxt-layers/desktop-coolify:local --format '{{.Id}}' | Out-String).Trim()
    if ($image -notmatch '^sha256:[a-f0-9]{64}$') { throw 'Prepared Coolify runtime required for operator password hashing.' }
    $hash=($password | docker run --rm -i --pull never --network none --read-only --cap-drop ALL --security-opt no-new-privileges --entrypoint php $image -r 'echo password_hash(trim(stream_get_contents(STDIN)), PASSWORD_BCRYPT, ["cost"=>12]);' | Out-String).Trim()
    if ($hash -notmatch '^\$2[aby]\$12\$[./A-Za-z0-9]{53}$') { throw 'Operator password hashing failed.' }
    [IO.File]::WriteAllText((Join-Path $gate 'users'),"operator:$hash")
    [IO.File]::WriteAllText((Join-Path $dir 'operator-password'),$password)
    [IO.File]::WriteAllText((Join-Path $dir 'pgadmin-password'),$pgPassword)
    $seaweedPassword=[Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
    [IO.File]::WriteAllText((Join-Path $dir 'seaweed-admin-password'),$seaweedPassword)
    [IO.File]::WriteAllText((Join-Path $dir 'seaweed-admin.toml'),('[admin]'+"`n"+'user = "operator"'+"`n"+('password = "{0}"' -f $seaweedPassword)))
    @{schemaVersion=1;seaweed=$ImageLock.SEAWEFS_IMAGE;temporal=$ImageLock.TEMPORAL_UI_IMAGE;pgadmin=$ImageLock.PGADMIN_IMAGE;valkey=$ImageLock.VALKEY_ADMIN_IMAGE} | ConvertTo-Json | Set-Content -LiteralPath $ready -Encoding utf8
}
foreach ($file in @('gate/users','operator-password','pgadmin-password','seaweed-admin-password','seaweed-admin.toml','profile.json')) {
    if (-not (Test-Path -LiteralPath (Join-Path $dir $file) -PathType Leaf)) { throw 'Incomplete operator profile; reconcile protected credentials without regenerating them.' }
}
$profile=Get-Content -Raw -LiteralPath $ready | ConvertFrom-Json -AsHashtable
if ($profile.schemaVersion -ne 1 -or $profile.temporal -cne $ImageLock.TEMPORAL_UI_IMAGE -or $profile.seaweed -cne $ImageLock.SEAWEFS_IMAGE -or $profile.pgadmin -cne $ImageLock.PGADMIN_IMAGE -or $profile.valkey -cne $ImageLock.VALKEY_ADMIN_IMAGE) { throw 'Installed administration image selections differ; explicit migration required.' }
if ([IO.File]::ReadAllText((Join-Path $gate 'users')) -notmatch '^operator:\$2[aby]\$12\$[./A-Za-z0-9]{53}$') { throw 'Invalid operator authentication profile.' }
$route=Join-Path $SupportDirectory 'routes/administration.yaml'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../desktop/administration/routes.yaml') -Destination "$route.next" -Force
[IO.File]::Move("$route.next",$route,$true)
