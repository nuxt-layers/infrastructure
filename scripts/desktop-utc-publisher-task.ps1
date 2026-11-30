#Requires -Version 7
function Get-DesktopUtcPublisherTask {
    Get-ScheduledTask -TaskPath '\' -TaskName 'NuxtLayers-UTC-Publisher' -ErrorAction SilentlyContinue
}
function Assert-DesktopUtcPublisherTask($Task) {
    if (-not $Task) {throw 'UTC publisher task is not registered.'}
    $expected=Join-Path (Get-DesktopUtcRoot) 'private/publisher/scripts/run-desktop-utc-publisher.ps1'
    $actions=@($Task.Actions)
    if ($Task.Description -cne 'NuxtLayers infrastructure-owned UTC evidence publisher v1' -or
        $actions.Count -ne 1 -or $actions[0].Arguments -notlike ('* -File "'+$expected+'"') -or
        $Task.Principal.RunLevel -ne 'Highest') {throw 'Refusing to manage an unrelated UTC task.'}
}
function Remove-DesktopUtcPublisherTask {
    $task=Get-DesktopUtcPublisherTask
    if ($task) {
        Assert-DesktopUtcPublisherTask $task
        Disable-ScheduledTask -InputObject $task | Out-Null
        Stop-ScheduledTask -InputObject $task
        Unregister-ScheduledTask -InputObject $task -Confirm:$false
    }
}
