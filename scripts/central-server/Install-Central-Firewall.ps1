$ErrorActionPreference = 'Stop'

function Set-DtitLocalSubnetRule {
    param(
        [Parameter(Mandatory=$true)][string]$Name,
        [Parameter(Mandatory=$true)][ValidateSet('TCP','UDP')][string]$Protocol,
        [Parameter(Mandatory=$true)][int]$Port
    )
    Get-NetFirewallRule -DisplayName $Name -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    New-NetFirewallRule -DisplayName $Name -Direction Inbound -Action Allow -Protocol $Protocol -LocalPort $Port -RemoteAddress LocalSubnet -Profile Any -Enabled True | Out-Null
    $rule = Get-NetFirewallRule -DisplayName $Name -ErrorAction Stop
    $addressFilter = $rule | Get-NetFirewallAddressFilter
    $portFilter = $rule | Get-NetFirewallPortFilter
    if ($rule.Enabled -ne 'True' -or $rule.Direction -ne 'Inbound' -or
        $addressFilter.RemoteAddress -notcontains 'LocalSubnet' -or
        $portFilter.Protocol -ne $Protocol -or
        ($portFilter.LocalPort -notcontains [string]$Port -and $portFilter.LocalPort -ne [string]$Port)) {
        throw ('DTIT firewall rule {0} is not correctly restricted to LocalSubnet.' -f $Name)
    }
    Write-Host ('Firewall configured: {0}/{1} allowed only from LocalSubnet.' -f $Protocol, $Port) -ForegroundColor Green
}

# HTTPS application APIs: local subnet only.
Set-DtitLocalSubnetRule -Name 'DTIT Central LAN TCP 8787' -Protocol TCP -Port 8787
# DNS-SD discovery: mDNS multicast query/response is limited to local subnet.
Set-DtitLocalSubnetRule -Name 'DTIT Central mDNS UDP 5353' -Protocol UDP -Port 5353
