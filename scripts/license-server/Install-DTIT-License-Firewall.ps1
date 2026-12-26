$ErrorActionPreference = 'Stop'
$ruleName = 'DTIT License LAN TCP 8788'

# RemoteAddress=LocalSubnet is the security boundary. Profile Any avoids
# accidental lockout when Windows classifies a trusted office LAN as Public.
# Recreate only this DTIT-owned rule; unrelated firewall rules are untouched.
Get-NetFirewallRule -DisplayName $ruleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule
New-NetFirewallRule -DisplayName $ruleName -Direction Inbound -Action Allow -Protocol TCP -LocalPort 8788 -RemoteAddress LocalSubnet -Profile Any -Enabled True | Out-Null

$rule = Get-NetFirewallRule -DisplayName $ruleName -ErrorAction Stop
$addressFilter = $rule | Get-NetFirewallAddressFilter
if ($rule.Enabled -ne 'True' -or $rule.Direction -ne 'Inbound' -or $addressFilter.RemoteAddress -notcontains 'LocalSubnet') {
    throw 'DTIT License firewall rule is not enabled and restricted to LocalSubnet.'
}
Write-Host 'Firewall configured: TCP 8788 is allowed only from the directly connected local subnet.' -ForegroundColor Green
