#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]{1,29}[a-z0-9]$')][string]$Owner,
      [Parameter(Mandatory)][string]$ImageLock,[switch]$AcceptObjectRestart)
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
. (Join-Path $PSScriptRoot 'desktop-provider-security.ps1')
if (-not $AcceptObjectRestart) { throw 'Explicit SeaweedFS restart approval required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or $env:COMPOSE_FILE -or $env:COMPOSE_PROJECT_NAME -or $env:LOCAL_CONFIG_DIR -or $env:SEAWEFS_IMAGE -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Unmodified Docker Desktop Linux context required.' }
$lock = Get-Content -LiteralPath $ImageLock -Raw | ConvertFrom-Json -AsHashtable
Ensure-DesktopRuntimeImage $lock.AWS_CLI_IMAGE 'AWS_CLI_IMAGE'
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\development'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
. (Join-Path $PSScriptRoot 'desktop-object-guard.ps1')
$shared=Enter-DesktopObjectGuard $dir
try {
    $guard = [IO.File]::Open((Join-Path $dir 's3-provision.lock'),'OpenOrCreate','ReadWrite','None')
    try {
    $path = Join-Path $dir 's3.json'
    $config = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json -AsHashtable
    $bucket = "nl-$Owner"
    $identity = "owner_$Owner"
    $target = Join-Path $dir "object-owners/$Owner"
    if ((Test-Path $target) -or @($config.identities | Where-Object name -eq $identity).Count) { throw 'Existing or partial owner state; reconcile explicitly.' }
    $operator = @($config.identities | Where-Object name -eq 'local_operator')
    if ($operator.Count -ne 1 -or @($operator[0].credentials).Count -ne 1 -or 'Admin' -notin $operator[0].actions) { throw 'Unexpected operator identity.' }
    $null = New-Item -ItemType Directory -Path $target
    $scratch = Join-Path $target 'operator-temporary'
    $null = New-Item -ItemType Directory -Path $scratch
    $awsConfig = Join-Path $target 'aws-config'
    "[default]`nregion = us-east-1`ns3 =`n    addressing_style = path" | Set-Content -LiteralPath $awsConfig -Encoding utf8
    function Invoke-S3($CredentialPath,[string[]]$Arguments) {
        docker run --rm --pull never --network nuxt-layers-development_application --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges -e HOME=/tmp -e AWS_EC2_METADATA_DISABLED=true -e AWS_PAGER= -e AWS_SHARED_CREDENTIALS_FILE=/run/credentials -e AWS_CONFIG_FILE=/run/aws-config --mount "type=bind,src=$CredentialPath,dst=/run/credentials,readonly" --mount "type=bind,src=$awsConfig,dst=/run/aws-config,readonly" $lock.AWS_CLI_IMAGE --endpoint-url http://seaweedfs:8333 s3api @Arguments
    }
    function Write-Credentials($Path,$Credential) {
        @('[default]',"aws_access_key_id = $($Credential.accessKey)","aws_secret_access_key = $($Credential.secretKey)") | Set-Content -LiteralPath $Path -Encoding utf8
    }
    try {
        $adminFile = Join-Path $scratch 'credentials'
        Write-Credentials $adminFile $operator[0].credentials[0]
        # Existing buckets are not adopted automatically; only create a new one.
        $buckets = (Invoke-S3 $adminFile @('list-buckets','--output','json') | Out-String) | ConvertFrom-Json
        if ($bucket -in @($buckets.Buckets.Name)) { throw 'Bucket already exists without a reconciled owner.' }
        Invoke-S3 $adminFile @('create-bucket','--bucket',$bucket) | Out-Null
    } finally { Remove-Item -LiteralPath $scratch -Recurse -Force }
    $credentials = @{accessKey=[Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(16)).ToLowerInvariant();secretKey=[Convert]::ToHexString([Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()}
    $config.identities += @{name=$identity;credentials=@($credentials);actions=@("Read:$bucket","Write:$bucket","List:$bucket","Tagging:$bucket")}
    $connection = @{endpoint='http://127.0.0.1:8333';region='us-east-1';forcePathStyle=$true;bucket=$bucket;accessKeyId=$credentials.accessKey;secretAccessKey=$credentials.secretKey}
    $connection | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $target 'connection.json') -Encoding utf8
    $tmp = "$path.next"
    $config | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $tmp -Encoding utf8
    [IO.File]::Move($tmp,$path,$true)
    . (Join-Path $PSScriptRoot 'desktop-object-security.ps1')
    $objectOverlay=@(Get-DesktopObjectSecurityOverlay $dir $root)
    if ($lock.PGADMIN_IMAGE -and -not $objectOverlay.Count) { throw 'Required private object profile is missing.' }
    $compose=@('compose','--project-name','nuxt-layers-development','--env-file',(Join-Path $dir 'development.env'),'-f',(Join-Path $root 'hosting/compose.local.yaml'))+$objectOverlay
    docker @compose up -d --pull never --no-build --no-deps --force-recreate seaweedfs
    $scoped = Join-Path $target 'credentials'
    Write-Credentials $scoped $credentials
    $ready = $false
    for ($i=0;$i -lt 15;$i++) {
        try { Invoke-S3 $scoped @('head-bucket','--bucket',$bucket) | Out-Null; $ready=$true; break } catch { Start-Sleep -Seconds 2 }
    }
    if (-not $ready) { throw 'Scoped bucket access not verified; retain partial state.' }
    Set-Content -LiteralPath (Join-Path $target 'access-observed') -Value ([datetime]::UtcNow.ToString('o'))
    Write-Host "Scoped bucket created: $bucket. Cross-bucket denial and Storage adapter acceptance are required before runtime use."
    } finally { $guard.Dispose() }
} finally { Exit-DesktopObjectGuard $shared }
