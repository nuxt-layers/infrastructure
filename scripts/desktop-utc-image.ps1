#Requires -Version 7
function Test-DesktopUtcImageIdentity {
    param([string]$Expected,[string]$Actual,[string]$ActualManifest)
    $digest='^sha256:[a-f0-9]{64}$'
    if ($Expected -cnotmatch $digest -or $Actual -cnotmatch $digest) {return $false}
    return ($Expected -ceq $Actual -or ($ActualManifest -cmatch $digest -and $ActualManifest -ceq $Expected))
}
function Confirm-DesktopUtcImageIdentity {
    param([string]$Expected,$Container)
    return (Test-DesktopUtcImageIdentity $Expected $Container.Image $Container.ImageManifestDescriptor.Digest)
}
# Operator-only reconciliation. A stopped, network-disabled probe resolves an immutable
# image reference through the same Docker engine that created the running witness.
function Confirm-DesktopUtcImageViaProbe {
    param([string]$Expected,$Container)
    if (Confirm-DesktopUtcImageIdentity $Expected $Container) {return $true}
    if ($Expected -cnotmatch '^sha256:[a-f0-9]{64}$' -or
        $Container.ImageManifestDescriptor.Digest -cnotmatch '^sha256:[a-f0-9]{64}$') {return $false}
    $probe=$null
    try {
        $resolved=(docker image inspect $Expected --format '{{.Id}}').Trim()
        if ($resolved -cne $Expected) {throw 'Recorded immutable image does not resolve exactly'}
        $probe=(docker create --pull never --network none --cap-drop ALL --read-only --security-opt no-new-privileges --label nuxt-layers.owner=utc-image-probe $Expected).Trim()
        if ($probe -cnotmatch '^[a-f0-9]{64}$') {throw 'Invalid probe container identity'}
        $rows=(docker inspect $probe | Out-String) | ConvertFrom-Json -NoEnumerate
        if ($rows.Count -ne 1 -or $rows[0].Id -cne $probe -or $rows[0].State.Running -or
            $rows[0].Config.Labels.'nuxt-layers.owner' -cne 'utc-image-probe' -or $rows[0].Config.Image -cne $Expected) {throw 'Unexpected image probe identity'}
        return ($rows[0].ImageManifestDescriptor.Digest -ceq $Container.ImageManifestDescriptor.Digest)
    } finally {
        if ($probe -cmatch '^[a-f0-9]{64}$') {docker rm $probe | Out-Null}
    }
}
