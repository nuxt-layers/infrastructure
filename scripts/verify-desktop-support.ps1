#Requires -Version 7
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ((docker context show).Trim() -ne 'desktop-linux' -or (docker info --format '{{.OperatingSystem}}').Trim() -notmatch 'Docker Desktop') { throw 'Docker Desktop Linux engine required.' }
$dir = Join-Path $env:LOCALAPPDATA 'NuxtLayers\support'
# curl uses explicit certificate trust, never disables verification.
curl.exe --fail --silent --show-error --noproxy '*' --cacert (Join-Path $dir 'certificates/ingress.crt') --resolve 'ingress.development.test:443:127.0.0.1' https://ingress.development.test/health
Write-Host 'PASS: local TLS route and health endpoint.'
Write-Host 'DNS acceptance: query ingress.development.test at 127.0.0.1 port 5353 with a port-aware DNS client; unknown names must not resolve.'
