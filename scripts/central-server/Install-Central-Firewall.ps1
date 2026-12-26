$ErrorActionPreference = 'Stop'
$ruleName = 'DTIT Central LAN TCP 8787'

# Allow only directly connected local-subnet clients. Profile Any avoids an
# accidental lockout when Windows classifies a trusted office LAN as Public.
# This does NOT expose the API to arbitrary Internet addresses.
Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName $ruleName -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8787 -RemoteAddress LocalSubnet -Profile Any -Enabled True | Out-Null

$rule = Get-NetFirewallRule -DisplayName $ruleName -ErrorAction Stop
$addressFilter = $rule | Get-NetFirewallAddressFilter
if ($rule.Enabled -ne 'True' -or $rule.Direction -ne 'Inbound' -or $addressFilter.RemoteAddress -notcontains 'LocalSubnet') {
    throw 'DTIT Central firewall rule is not enabled and restricted to LocalSubnet.'
}
Write-Host 'Firewall configured: TCP 8787 is allowed only from the directly connected local subnet.' -ForegroundColor Green
