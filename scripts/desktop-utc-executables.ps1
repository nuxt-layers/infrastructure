#Requires -Version 7
# Permit alternative machine installation paths, not user-writable executables.
function Assert-DesktopUtcExecutable([string]$Path,[string]$Name) {
    $full=[IO.Path]::GetFullPath($Path)
    $item=Get-Item -LiteralPath $full -Force
    if ($item.PSIsContainer -or $item.Name -ine $Name) {throw "Expected $Name executable: $full"}
    $trusted=@('S-1-5-18','S-1-5-32-544','S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464')
    $write=[Security.AccessControl.FileSystemRights]'Write,Delete,DeleteSubdirectoriesAndFiles,ChangePermissions,TakeOwnership'
    $rootWrite=[Security.AccessControl.FileSystemRights]'DeleteSubdirectoriesAndFiles,ChangePermissions,TakeOwnership'
    $current=$item
    while ($current) {
        if ($current.Attributes -band [IO.FileAttributes]::ReparsePoint) {throw "Reparse point in executable path: $($current.FullName)"}
        $acl=Get-Acl -LiteralPath $current.FullName
        if ($acl.GetOwner([Security.Principal.SecurityIdentifier]).Value -notin $trusted) {throw "Executable path owner is not a machine authority: $($current.FullName)"}
        $mask=if ($current.PSIsContainer -and -not $current.Parent) {$rootWrite} else {$write}
        foreach ($rule in $acl.GetAccessRules($true,$true,[Security.Principal.SecurityIdentifier])) {
            if ($rule.AccessControlType -eq 'Allow' -and
                -not ($rule.PropagationFlags -band [Security.AccessControl.PropagationFlags]::InheritOnly) -and
                ($rule.FileSystemRights -band $mask) -and $rule.IdentityReference.Value -notin $trusted) {
                throw "Non-administrator write authority on executable path: $($current.FullName)"
            }
        }
        $current=if ($current.PSIsContainer) {$current.Parent} else {$current.Directory}
    }
    return $full
}
