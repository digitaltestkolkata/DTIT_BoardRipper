# DTIT Central LAN diagnostics (Windows PowerShell 5.1 compatible)
# Read-only: does not modify firewall, certificates, database, or Library data.
$ErrorActionPreference = 'Continue'
$serverName = $env:COMPUTERNAME
$dataRoot = Join-Path $env:ProgramData 'DTIT\Central'
$certPath = Join-Path $dataRoot 'central-server.crt'

Write-Host ''
Write-Host 'DTIT CENTRAL LAN DIAGNOSTICS' -ForegroundColor Cyan
Write-Host 'Mode: LAN ONLY - remote/VPN access is not supported by this deployment.'
Write-Host ('Computer: {0}' -f $serverName)
Write-Host ('Recommended endpoint: https://{0}:8787' -f $serverName)
Write-Host ('License endpoint: https://{0}:8788' -f $serverName)
Write-Host ''

Write-Host '1. Network adapters and active IPv4 addresses' -ForegroundColor Yellow
$profiles = @(Get-NetConnectionProfile -ErrorAction SilentlyContinue)
foreach ($profile in $profiles) {
    Write-Host ('  {0}: {1} ({2})' -f $profile.InterfaceAlias, $profile.NetworkCategory, $profile.IPv4Connectivity)
}
$addresses = @(Get-NetIPAddress -AddressFamily IPv4 -AddressState Preferred -ErrorAction SilentlyContinue |
    Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
    Sort-Object InterfaceIndex)
if ($addresses.Count -eq 0) { Write-Warning 'No active LAN IPv4 address found.' }
foreach ($address in $addresses) {
    Write-Host ('  {0}  {1}/{2}' -f $address.InterfaceAlias, $address.IPAddress, $address.PrefixLength)
}

Write-Host ''
Write-Host '2. TCP listeners' -ForegroundColor Yellow
foreach ($port in @(8787,8788)) {
    $listeners = @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)
    if ($listeners.Count -gt 0) {
        Write-Host ('  TCP {0}: LISTENING ({1})' -f $port, (($listeners | Select-Object -ExpandProperty LocalAddress -Unique) -join ', ')) -ForegroundColor Green
    } else {
        Write-Warning ('TCP {0}: NOT LISTENING' -f $port)
    }
}

Write-Host ''
Write-Host '3. LAN firewall rules' -ForegroundColor Yellow
$expected = @(
    @{ Name = 'DTIT Central LAN TCP 8787'; Port = 8787 },
    @{ Name = 'DTIT License LAN TCP 8788'; Port = 8788 },
    @{ Name = 'DTIT Central mDNS UDP 5353'; Port = 5353; Protocol = 'UDP' }
)
foreach ($item in $expected) {
    $rules = @(Get-NetFirewallRule -DisplayName $item.Name -ErrorAction SilentlyContinue | Where-Object { $_.Enabled -eq 'True' -and $_.Direction -eq 'Inbound' -and $_.Action -eq 'Allow' })
    $valid = $false
    foreach ($rule in $rules) {
        $portFilter = $rule | Get-NetFirewallPortFilter
        $addressFilter = $rule | Get-NetFirewallAddressFilter
        if (($portFilter.LocalPort -contains [string]$item.Port -or $portFilter.LocalPort -eq [string]$item.Port) -and
            (-not $item.Protocol -or $portFilter.Protocol -eq $item.Protocol) -and
            ($addressFilter.RemoteAddress -contains 'LocalSubnet' -or $addressFilter.RemoteAddress -eq 'LocalSubnet')) {
            $valid = $true
        }
    }
    if ($valid) { Write-Host ('  {0}: enabled, LocalSubnet scoped' -f $item.Name) -ForegroundColor Green }
    else { Write-Warning ('{0}: missing or not scoped to LocalSubnet. Run the Server installer repair or approved firewall setup.' -f $item.Name) }
}

Write-Host ''
Write-Host '4. Hostname resolution' -ForegroundColor Yellow
try {
    [System.Net.Dns]::GetHostAddresses($serverName) | ForEach-Object { Write-Host ('  {0}' -f $_.IPAddressToString) }
} catch { Write-Warning ('Hostname lookup failed: {0}' -f $_.Exception.Message) }

Write-Host ''
Write-Host '5. Existing TLS identity' -ForegroundColor Yellow
if (Test-Path -LiteralPath $certPath) {
    $cert = New-Object System.Security.Cryptography.X509Certificates.X509Certificate2($certPath)
    Write-Host ('  Subject: {0}' -f $cert.Subject)
    Write-Host ('  Expires: {0}' -f $cert.NotAfter)
    Write-Host ('  SHA-256: {0}' -f (Get-FileHash -Algorithm SHA256 -LiteralPath $certPath).Hash)
    $san = $cert.Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.17' }
    if ($san) { Write-Host ('  SAN: {0}' -f $san.Format($false)) }
    else { Write-Warning 'Certificate has no Subject Alternative Name extension.' }
    if ($cert.NotAfter -le (Get-Date)) { Write-Warning 'Central TLS certificate is expired.' }
} else { Write-Warning ('Central TLS certificate missing: {0}' -f $certPath) }

Write-Host ''
Write-Host '6. Local HTTPS health (loopback diagnostic only)' -ForegroundColor Yellow
try {
    $health = & curl.exe -k -sS --max-time 5 'https://127.0.0.1:8787/api/health' 2>$null
    if ($LASTEXITCODE -eq 0 -and $health -match '"status"\s*:\s*"ok"') {
        Write-Host '  Central API: HEALTHY' -ForegroundColor Green
    } else { Write-Warning 'Central API health check did not return status=ok.' }
} catch { Write-Warning ('Health check failed: {0}' -f $_.Exception.Message) }

Write-Host ''
Write-Host '7. Scale and deployment notes' -ForegroundColor Yellow
Write-Host '  Target client capacity: 50+ PCs on the same LAN.'
Write-Host '  Use wired Ethernet for the Server and preferably for fixed Client PCs.'
Write-Host '  Use a business-grade switch/router and avoid guest Wi-Fi/client isolation.'
Write-Host '  DHCP reservations are recommended for predictable LAN operations; clients should still use the server hostname.'
Write-Host '  Do not expose TCP 8787/8788 through router port forwarding.'
Write-Host '  mDNS auto-discovery is a separate application feature; this diagnostic does not claim it is installed.'
Write-Host ''
Write-Host 'Diagnostics complete. This script made no changes.' -ForegroundColor Cyan
