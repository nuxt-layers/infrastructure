#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param([switch]$Apply)
$ErrorActionPreference = 'Stop'
$id = '{40E0AC32-46A5-438A-A0B2-2B479E8F2E90}'
function Test-Boundary {
    $profiles = @(Get-NetFirewallProfile -PolicyStore ActiveStore)
    if ($profiles.Count -ne 3 -or @($profiles | Where-Object { "$($_.Enabled)" -ne 'True' -or "$($_.DefaultInboundAction)" -ne 'Block' }).Count) {
        throw 'Windows firewall profiles must be enabled with default inbound Block.'
    }
    $mappings = @(Get-NetNatStaticMapping)
    if ($mappings.Count) { throw 'Static NAT mappings exist; review before proceeding.' }
    $proxy = @(netsh interface portproxy show all)
    if ($LASTEXITCODE -ne 0 -or ($proxy -match '^\s*\S+\s+\d+\s+\S+\s+\d+\s*$')) {
        throw 'Port proxy mappings exist or inspection failed.'
    }
    $config = Join-Path $env:USERPROFILE '.wslconfig'
    if (Test-Path $config) {
        $modes = @(Get-Content $config | Where-Object { $_ -match '^\s*networkingMode\s*=' })
        if ($modes.Count -gt 1 -or ($modes.Count -eq 1 -and $modes[0] -notmatch '^\s*networkingMode\s*=\s*nat\s*$')) {
            throw 'WSL must use NAT networking; review .wslconfig manually.'
        }
        if (Get-Content $config | Where-Object { $_ -match '^\s*firewall\s*=\s*false' }) {
            throw 'WSL firewall must not be disabled.'
        }
    }
}
Test-Boundary
if ($Apply -and $PSCmdlet.ShouldProcess('WSL VM creator (all distributions)', 'Apply persistent inbound-block firewall policy')) {
    Set-NetFirewallHyperVVMSetting -Name $id -Enabled True -DefaultInboundAction Block -DefaultOutboundAction Allow -LoopbackEnabled True -AllowHostPolicyMerge False
}
$s = Get-NetFirewallHyperVVMSetting -Name $id -PolicyStore ActiveStore
$s | Format-List
foreach ($pair in @{Enabled='True';DefaultInboundAction='Block';DefaultOutboundAction='Allow';LoopbackEnabled='True';AllowHostPolicyMerge='False'}.GetEnumerator()) {
    if ([string]$s.($pair.Key) -ne $pair.Value) { throw "Effective Hyper-V policy mismatch: $($pair.Key)" }
}

# Explicit blocks discovered by independent LAN acceptance. Default inbound
# Block alone does not override pre-existing allow rules.
$blocks = @(
    @{Name='NuxtInfrastructure-Block-RPC'; DisplayName='Nuxt Infrastructure - Block inbound RPC'; Protocol='TCP'; Ports=@('135')},
    @{Name='NuxtInfrastructure-Block-NetBIOS'; DisplayName='Nuxt Infrastructure - Block inbound NetBIOS'; Protocol='UDP'; Ports=@('137','138')}
)
foreach ($block in $blocks) {
    if ($Apply -and $PSCmdlet.ShouldProcess($block.Name, 'Ensure persistent inbound block')) {
        $existing = Get-NetFirewallRule -PolicyStore PersistentStore -Name $block.Name -ErrorAction SilentlyContinue
        if (-not $existing) {
            New-NetFirewallRule -PolicyStore PersistentStore -Name $block.Name -DisplayName $block.DisplayName -Direction Inbound -Protocol $block.Protocol -LocalPort $block.Ports -Action Block -Profile Any | Out-Null
        }
    }
    $rule = @(Get-NetFirewallRule -PolicyStore ActiveStore -Name $block.Name)
    if ($rule.Count -ne 1 -or "$($rule[0].Enabled)" -ne 'True' -or "$($rule[0].Direction)" -ne 'Inbound' -or "$($rule[0].Action)" -ne 'Block' -or "$($rule[0].Profile)" -ne 'Any') {
        throw "Effective firewall rule mismatch: $($block.Name)"
    }
    $port = Get-NetFirewallPortFilter -AssociatedNetFirewallRule $rule[0]
    $address = Get-NetFirewallAddressFilter -AssociatedNetFirewallRule $rule[0]
    if ("$($port.Protocol)" -ne $block.Protocol -or (Compare-Object @($port.LocalPort | Sort-Object) @($block.Ports | Sort-Object)) -or "$($port.RemotePort)" -ne 'Any' -or "$($address.LocalAddress)" -ne 'Any' -or "$($address.RemoteAddress)" -ne 'Any') {
        throw "Effective firewall filter mismatch: $($block.Name)"
    }
}

Write-Host 'PASS: Windows baseline settings. Router, effective explicit allow rules, runtime NAT and external probes remain independent gates.'
