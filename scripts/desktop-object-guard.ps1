#Requires -Version 7
# Dot-source only. Exclusive directory creation is shared with the Linux
# management worker; never remove a guard owned by a different writer.
function Enter-DesktopObjectGuard([string]$DevelopmentDirectory) {
    $dir=Join-Path $DevelopmentDirectory 'object-control'
    $null=New-Item -ItemType Directory -Path $dir -Force
    $guard=Join-Path $dir 'write.guard'
    $null=New-Item -ItemType Directory -Path $guard -ErrorAction Stop
    try {
        [IO.File]::WriteAllText((Join-Path $guard 'owner'),'host')
        return $guard
    } catch {
        Remove-Item -LiteralPath $guard -Recurse -Force
        throw
    }
}
function Exit-DesktopObjectGuard([string]$Guard) {
    if (-not $Guard -or -not (Test-Path -LiteralPath $Guard -PathType Container)) { return }
    if ([IO.File]::ReadAllText((Join-Path $Guard 'owner')) -cne 'host') { throw 'Object guard ownership differs; reconcile explicitly.' }
    Remove-Item -LiteralPath (Join-Path $Guard 'owner') -Force
    Remove-Item -LiteralPath $Guard
}
