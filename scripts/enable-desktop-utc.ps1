#Requires -Version 7
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$BaseImage,
    [Parameter(Mandatory)][string]$ChronyVersion,
    [Parameter(Mandatory)][ValidateNotNullOrEmpty()][string]$ApprovalReference,
    [Parameter(Mandatory)][string]$ConsumerSid,
    [switch]$AcceptHostTimeChange
)
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
if (-not $AcceptHostTimeChange) { throw 'Explicit approval of host time policy required.' }
if ($BaseImage -notmatch '^debian:[a-zA-Z0-9._-]+@sha256:[a-f0-9]{64}$' -or $ChronyVersion -notmatch '^[0-9][a-zA-Z0-9.+:~\-]+$') { throw 'Reviewed Debian base digest and exact chrony package version required.' }
if ($env:DOCKER_HOST -or $env:DOCKER_CONTEXT -or (docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) { throw 'Domain-managed Windows time policy is not supported by this procedure.' }
if (Test-Path 'HKLM:\SOFTWARE\Policies\Microsoft\W32Time') { throw 'Group-policy-managed time configuration requires its own operator procedure.' }
$dir=Join-Path $PSScriptRoot '../desktop/time'
$policy=Get-Content (Join-Path $dir 'policy.json') -Raw | ConvertFrom-Json
. (Join-Path $PSScriptRoot 'desktop-utc-state.ps1')
. (Join-Path $PSScriptRoot 'desktop-utc-image.ps1')
$root=Get-DesktopUtcRoot
$state=Join-Path $root 'private'
$consumer=Join-Path $root 'consumer'
if ((Test-Path (Join-Path $state 'rollback.json')) -or (Test-Path (Join-Path $state 'applied.json'))) {throw 'An active or interrupted native UTC policy exists. Restore it before applying a new policy.'}
Initialize-DesktopUtcDirectory $root $ConsumerSid
Initialize-DesktopUtcDirectory $state ''
Initialize-DesktopUtcDirectory $consumer $ConsumerSid
Assert-DesktopUtcDirectory $root
Assert-DesktopUtcDirectory $state
Assert-DesktopUtcDirectory $consumer
$expectedNts=@($policy.ntsPeers | Sort-Object)
$actualNts=@(Get-Content (Join-Path $dir 'chrony.conf') | Where-Object {$_ -match '^server\s+'} | ForEach-Object {if ($_ -notmatch '^server\s+([^ ]+)\s+nts\b') {throw 'Non-NTS witness peer'}; $Matches[1]} | Sort-Object)
if (($actualNts -join ',') -cne ($expectedNts -join ',')) {throw 'Witness policy differs from configured sources.'}
# Build before touching native time or the running witness.
docker build --build-arg "BASE_IMAGE=$BaseImage" --build-arg "CHRONY_VERSION=$ChronyVersion" -t nuxt-layers-utc-witness:local $dir
$image=(docker image inspect nuxt-layers-utc-witness:local --format '{{.Id}}').Trim()
$name='nuxt-layers-utc-witness'
$old=@(docker ps -a --filter "name=^/${name}$" --format '{{.ID}}')
$created=$false
if ($old.Count) {
    if ($old.Count -ne 1) {throw 'Ambiguous existing witness.'}
    $existing=@(docker inspect $old[0] | ConvertFrom-Json)[0]
    if ($existing.Config.Labels.'nuxt-layers.owner' -cne 'utc-witness' -or
        $existing.Config.Labels.'nuxt-layers.policy' -cne $policy.revision -or
        -not (Confirm-DesktopUtcImageViaProbe $image $existing) -or -not $existing.State.Running -or
        $existing.HostConfig.Privileged -or -not $existing.HostConfig.ReadonlyRootfs -or
        'ALL' -notin $existing.HostConfig.CapDrop -or $existing.HostConfig.CapAdd -or
        $existing.HostConfig.PortBindings -and @($existing.HostConfig.PortBindings.PSObject.Properties).Count -gt 0 -or
        @($existing.Mounts | Where-Object {$_.Type -ne 'tmpfs'}).Count -gt 0) {
        throw 'Existing witness differs from the intended isolated runtime; operator reconciliation required.'
    }
    Write-Host 'Resuming the existing isolated witness; no native policy was previously applied.'
} else {
    docker run -d --name $name --label nuxt-layers.owner=utc-witness --label "nuxt-layers.policy=$($policy.revision)" --restart unless-stopped --cap-drop ALL --security-opt no-new-privileges --read-only --tmpfs /run/chrony:rw,noexec,nosuid,nodev,size=1m,mode=0700,uid=0,gid=0 --tmpfs /var/lib/chrony:rw,noexec,nosuid,nodev,size=1m,mode=0700,uid=0,gid=0 $image | Out-Null
    $created=$true
}
# Confirm the isolated witness daemon actually starts before modifying Windows Time.
try {
    Start-Sleep -Seconds 3
    docker exec $name chronyc tracking | Out-Host
    $running=(docker inspect $name | Out-String) | ConvertFrom-Json -NoEnumerate
    if ($running.Count -ne 1 -or -not (Confirm-DesktopUtcImageViaProbe $image $running[0])) {throw 'Running witness does not match reviewed image'}
    # Save the immutable platform manifest where available; avoid future index/attestation churn.
    if ($running[0].ImageManifestDescriptor.Digest -cmatch '^sha256:[a-f0-9]{64}$') {
        $image=$running[0].ImageManifestDescriptor.Digest
    } else {$image=$running[0].Image}
} catch {
    docker logs --tail 30 $name | Out-Host
    if ($created) {docker rm -f $name | Out-Null}
    throw
}
# Retain native policy evidence before modifying a workstation time service.
$prior=Join-Path $state ('prior-'+[guid]::NewGuid().ToString()+'.txt')
$parameters='HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Parameters'
$config='HKLM:\SYSTEM\CurrentControlSet\Services\W32Time\Config'
$backup=[ordered]@{parameters=(Get-ItemProperty $parameters | Select-Object Type,NtpServer);config=(Get-ItemProperty $config | Select-Object MinPollInterval,MaxPollInterval);service=(Get-CimInstance Win32_Service -Filter "Name='W32Time'" | Select-Object StartMode,State);delayedAutoStart=(Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\W32Time' -Name DelayedAutoStart -ErrorAction SilentlyContinue).DelayedAutoStart}
if ($backup.service.StartMode -notin @('Auto','Manual','Disabled') -or $backup.service.State -notin @('Running','Stopped')) {throw 'Unsupported original Windows Time service state.'}
# Registry/CIM snapshot does not require the service to be running. Preserve it before any mutation.
$backupJson=$backup | ConvertTo-Json -Depth 5
$backupJson | Set-Content -LiteralPath ($prior+'.json')
if ($backup.service.State -eq 'Running') {
    w32tm /query /configuration | Set-Content -LiteralPath $prior
} else {
    'Windows Time service stopped at baseline; see corresponding JSON registry and service snapshot.' | Set-Content -LiteralPath $prior
}
$rollback=Join-Path $state 'rollback.json'
$temp=Join-Path $state ('rollback-'+[guid]::NewGuid().ToString()+'.tmp')
[IO.File]::WriteAllText($temp,$backupJson,[Text.UTF8Encoding]::new($false))
[IO.File]::Move($temp,$rollback)
# Invalidate prior applied evidence before any native policy mutation.
Remove-Item -LiteralPath (Join-Path $state 'applied.json') -ErrorAction SilentlyContinue
$peers=($policy.windowsPeers | ForEach-Object { "$_,0x8" }) -join ' '
Set-Service W32Time -StartupType Automatic
Start-Service W32Time
# Keep native poll intervals within the freshness policy (2^6 to 2^8 seconds).
Set-ItemProperty $config -Name MinPollInterval -Value 6
Set-ItemProperty $config -Name MaxPollInterval -Value 8
w32tm /config "/manualpeerlist:$peers" /syncfromflags:manual /update | Out-Host
$record=[ordered]@{schemaVersion=1;revision=$policy.revision;policyHash=(Get-FileHash (Join-Path $dir 'policy.json') -Algorithm SHA256).Hash;imageId=$image;approvalReference=$ApprovalReference;operator=[Environment]::UserName;configuredAt=[datetime]::UtcNow.ToString('o');priorEvidence=[IO.Path]::GetFileName($prior)}
$record | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $state 'applied.json')
try { w32tm /resync /rediscover | Out-Host } catch { Write-Warning 'Immediate resynchronisation did not succeed; live assurance remains unverified. Inspect Windows Time and retry resynchronisation, not provisioning.' }
Write-Host 'Configuration applied; verified UTC requires get-desktop-utc-status.ps1 and live acceptance.'
