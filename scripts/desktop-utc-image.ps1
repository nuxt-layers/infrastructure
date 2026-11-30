#Requires -Version 7
# Compare immutable image identity, including the platform manifest of a containerd image index.
function Test-DesktopUtcImageIdentity {
    param([string]$Expected,[string]$Actual,[string]$ActualManifest,[string[]]$ApprovedManifests=@())
    $digest='^sha256:[a-f0-9]{64}$'
    if ($Expected -cnotmatch $digest -or $Actual -cnotmatch $digest) {return $false}
    if ($Expected -ceq $Actual) {return $true}
    if ($ActualManifest -cnotmatch $digest) {return $false}
    return ($ActualManifest -ceq $Expected -or $ActualManifest -cin $ApprovedManifests)
}
function Confirm-DesktopUtcImageIdentity {
    param([string]$Expected,$Container)
    $actual=[string]$Container.Image
    $manifest=[string]$Container.ImageManifestDescriptor.Digest
    if (Test-DesktopUtcImageIdentity $Expected $actual $manifest) {return $true}
    if ($Expected -cnotmatch '^sha256:[a-f0-9]{64}$' -or $manifest -cnotmatch '^sha256:[a-f0-9]{64}$') {return $false}
    try {
        # Resolve the recorded immutable digest, never the mutable witness tag.
        $report=(docker image inspect --manifests $Expected | Out-String) | ConvertFrom-Json -NoEnumerate
        if ($report.Count -ne 1 -or $report[0].Id -cne $Expected) {return $false}
        $approved=@($report[0].Manifests | Where-Object {$_.Kind -eq 'image'} | ForEach-Object {$_.Descriptor.Digest})
        return (Test-DesktopUtcImageIdentity $Expected $actual $manifest $approved)
    } catch {
        Write-Verbose 'Unable to resolve recorded immutable image manifest membership.'
        return $false
    }
}
