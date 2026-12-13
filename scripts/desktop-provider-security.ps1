# Fresh-install provider security selections; dot-source only.
# Source digests remain separate from local, content-addressed runtime identities.
function Get-DesktopPatchedProviders {
    [ordered]@{
        DOCKER_CLI_IMAGE='docker-cli'
        COOLIFY_POSTGRES_IMAGE='gosu'
        COOLIFY_REDIS_IMAGE='debian'
        COREDNS_IMAGE='coredns'
        RESTIC_IMAGE='alpine'
        TEMPORAL_SERVER_IMAGE='alpine'
        TEMPORAL_ADMIN_IMAGE='alpine'
        NGINX_IMAGE='alpine'
        AWS_CLI_IMAGE='amazon'
        MAINTENANCE_IMAGE='powershell'
        PGADMIN_IMAGE='pgadmin'
        TEMPORAL_UI_IMAGE='temporal-ui'
        VALKEY_ADMIN_IMAGE='valkey-admin'
    }
}
function Assert-DesktopRuntimeImage {
    param([string]$Reference,[string]$Role,[string]$LegacyPrefix)
    if ($Reference -match '^sha256:[a-f0-9]{64}$') {
        $entry=@(docker image inspect --format '{{json .}}' $Reference | ConvertFrom-Json -AsHashtable)
        if ($entry.Count -ne 1 -or $entry[0].Id -cne $Reference -or
            $entry[0].Config.Labels['org.nuxt-layers.desktop.provider'] -cne $Role) {
            throw "Prepared local provider image unavailable or wrong role: $Role"
        }
        return
    }
    if ($Reference -notmatch '^[a-zA-Z0-9./:_-]+@sha256:[a-f0-9]{64}$' -or
        ($LegacyPrefix -and -not $Reference.StartsWith("$LegacyPrefix@",[StringComparison]::Ordinal))) {
        throw "Reviewed immutable provider image required: $Role"
    }
}
function Ensure-DesktopRuntimeImage {
    param([string]$Reference,[string]$Role,[string]$LegacyPrefix)
    Assert-DesktopRuntimeImage $Reference $Role $LegacyPrefix
    if ($Reference -notmatch '^sha256:') {
        $present=$false
        try {
            $id=(docker image inspect --format '{{.Id}}' $Reference 2>$null | Out-String).Trim()
            $present=$LASTEXITCODE -eq 0 -and $id -match '^sha256:[a-f0-9]{64}$'
        } catch { $present=$false }
        if (-not $present) { docker pull $Reference | Out-Null }
    }
}

# Verify that the runtime lock replaces only the explicitly reviewed provider roles.
function Get-PreparedProviderReferences {
    param([System.Collections.IDictionary]$Plan)
    if (-not $Plan.runtimeLock -or $Plan.runtimeLockHash -ne (Get-FileHash -LiteralPath $Plan.runtimeLock -Algorithm SHA256).Hash) { throw 'Prepared runtime lock missing or changed.' }
    $source=Get-Content -Raw -LiteralPath $Plan.imageLock | ConvertFrom-Json -AsHashtable
    $runtime=Get-Content -Raw -LiteralPath $Plan.runtimeLock | ConvertFrom-Json -AsHashtable
    $patched=Get-DesktopPatchedProviders
    if ($source.Count -ne $runtime.Count) { throw 'Runtime lock key count differs.' }
    $references=[ordered]@{}
    foreach ($name in $source.Keys) {
        if (-not $runtime.Contains($name)) { throw "Runtime lock key missing: $name" }
        if (-not $patched.Contains($name)) {
            if ($source[$name] -cne $runtime[$name]) { throw "Unexpected runtime lock substitution: $name" }
            continue
        }
        $id=$runtime[$name]
        if ($id -notmatch '^sha256:[a-f0-9]{64}$') { throw "Prepared derivative required: $name" }
        Assert-DesktopRuntimeImage $id $name
        $base=$source[$name]
        $actual=(docker image inspect --format '{{index .Config.Labels "org.nuxt-layers.desktop.source"}}' $id | Out-String).Trim()
        if ($base -cne $actual) { throw "Provider source identity differs: $name" }
        $references["provider-$name"]=$id
    }
    foreach ($name in $patched.Keys) { if (-not $references.Contains("provider-$name")) { throw "Missing prepared provider: $name" } }
    return $references
}
function Get-DesktopBuildOnlyRoles {
    @('POSTGRES_BASE','GO_BUILD_IMAGE','MANAGEMENT_BASE_IMAGE','COOLIFY_IMAGE','JAVA_IMAGE','NODE_BUILD_IMAGE') + @((Get-DesktopPatchedProviders).Keys)
}
