#Requires -Version 7
# Shared Windows operator-owned state; never store evidence in an application-writable checkout.
function Get-DesktopUtcRoot {
    Join-Path $env:ProgramData 'NuxtLayers-UTC'
}
function Initialize-DesktopUtcDirectory {
    param([string]$Path,[string]$ReaderSid)
    $admin=[Security.Principal.SecurityIdentifier]::new('S-1-5-32-544')
    $system=[Security.Principal.SecurityIdentifier]::new('S-1-5-18')
    if (Test-Path -LiteralPath $Path) {
        $item=Get-Item -LiteralPath $Path -Force
        if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Unsafe UTC state path'}
        $existing=Get-Acl -LiteralPath $Path
        if ($existing.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne $admin.Value) {throw 'Existing UTC directory is not administrator-owned'}
        if (@(Get-ChildItem -LiteralPath $Path -Force).Count) {throw 'Refusing to overwrite nonempty UTC state directory; restore or inspect first'}
    } else {New-Item -ItemType Directory -Path $Path | Out-Null}
    $acl=[Security.AccessControl.DirectorySecurity]::new()
    $acl.SetOwner($admin)
    $acl.SetAccessRuleProtection($true,$false)
    foreach ($sid in @($admin,$system)) {
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'FullControl','ContainerInherit,ObjectInherit','None','Allow'))
    }
    if ($ReaderSid) {
        $sid=[Security.Principal.SecurityIdentifier]::new($ReaderSid)
        $acl.AddAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,'ReadAndExecute','ContainerInherit,ObjectInherit','None','Allow'))
    }
    Set-Acl -LiteralPath $Path -AclObject $acl
}
function Assert-DesktopUtcDirectory {
    param([string]$Path)
    $item=Get-Item -LiteralPath $Path -Force
    if (-not $item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {throw 'Unsafe UTC state path'}
    $acl=Get-Acl -LiteralPath $Path
    if (-not $acl.AreAccessRulesProtected -or $acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -ne 'S-1-5-32-544') {throw 'UTC directory ACL not protected'}
    $writeMask=[Security.AccessControl.FileSystemRights]'Write,Delete,DeleteSubdirectoriesAndFiles,ChangePermissions,TakeOwnership'
    foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
        if ($rule.AccessControlType -eq 'Allow' -and ($rule.FileSystemRights -band $writeMask) -and $rule.IdentityReference.Value -notin @('S-1-5-32-544','S-1-5-18')) {throw 'Unexpected UTC directory writer'}
    }
}
