# Fresh-install provider security selections; dot-source only.
# Source digests remain separate from local, content-addressed runtime identities.
function Get-DesktopPatchedProviders {
    [ordered]@{
        COOLIFY_POSTGRES_IMAGE='gosu'
        COOLIFY_REDIS_IMAGE='debian'
        COREDNS_IMAGE='coredns'
        RESTIC_IMAGE='alpine'
        TEMPORAL_SERVER_IMAGE='alpine'
        TEMPORAL_ADMIN_IMAGE='alpine'
        NGINX_IMAGE='alpine'
        AWS_CLI_IMAGE='amazon'
        MAINTENANCE_IMAGE='powershell'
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
    if ($Reference -notmatch '^sha256:') { docker pull $Reference | Out-Null }
}
