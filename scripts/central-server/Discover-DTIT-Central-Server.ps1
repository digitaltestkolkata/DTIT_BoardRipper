[CmdletBinding()]
param(
    [ValidateRange(250,5000)][int]$ConnectTimeoutMs = 500,
    [ValidateRange(1,10)][int]$MaxPrefixes = 4,
    [string]$ReportPath
)
$ErrorActionPreference = 'Stop'
function Test-TcpPort {
    param([string]$Address,[int]$Port,[int]$TimeoutMs)
    $client=[Net.Sockets.TcpClient]::new()
    try {
        $task=$client.ConnectAsync($Address,$Port)
        if(-not $task.Wait($TimeoutMs)){return $false}
        return $client.Connected
    } catch { return $false }
    finally { $client.Dispose() }
}
function Test-TrustedHealth {
    param([string]$BaseUrl,[string]$Path)
    try {
        $response=Invoke-WebRequest -Uri ($BaseUrl+$Path) -Method Get -TimeoutSec 3 -UseBasicParsing -ErrorAction Stop
        if($response.StatusCode -lt 200 -or $response.StatusCode -ge 300){return $false}
        return ([string]$response.Content -match '"status"\s*:\s*"ok"')
    } catch { return $false }
}
$adapters=@(Get-NetIPConfiguration -ErrorAction Stop | Where-Object {
    $_.NetAdapter.Status -eq 'Up' -and $_.IPv4Address -and $_.IPv4DefaultGateway
})
if($adapters.Count -eq 0){throw 'No active LAN adapter with IPv4 default gateway was detected.'}
$prefixes=[Collections.Generic.List[object]]::new()
foreach($adapter in $adapters){
    foreach($address in $adapter.IPv4Address){
        $ip=[Net.IPAddress]::Parse($address.IPAddress)
        if($ip.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork -or $address.IPAddress -like '127.*' -or $address.IPAddress -like '169.254.*'){continue}
        $prefix=[int]$address.PrefixLength
        if($prefix -lt 16 -or $prefix -gt 24){continue}
        $bytes=$ip.GetAddressBytes()
        [uint32]$value=([uint32]$bytes[0] -shl 24) -bor ([uint32]$bytes[1] -shl 16) -bor ([uint32]$bytes[2] -shl 8) -bor [uint32]$bytes[3]
        [uint32]$mask=[uint32]::MaxValue -shl (32-$prefix)
        [uint32]$network=$value -band $mask
        $key=('{0}/{1}' -f ([Net.IPAddress]::new([byte[]]@(($network -shr 24) -band 255,($network -shr 16) -band 255,($network -shr 8) -band 255,$network -band 255))),$prefix)
        if(-not (@($prefixes | Where-Object {$_.key -eq $key}).Count)){ $prefixes.Add([pscustomobject]@{key=$key;network=$network;prefix=$prefix}) }
    }
}
if($prefixes.Count -gt $MaxPrefixes){$prefixes=@($prefixes | Select-Object -First $MaxPrefixes)}
$found=[Collections.Generic.List[object]]::new()
foreach($item in $prefixes){
    $hostBits=32-[int]$item.prefix
    if($hostBits -gt 9){Write-Warning ('Skipping broad subnet {0}; automatic discovery is limited to 510 hosts per prefix.' -f $item.key);continue}
    $count=[uint32](1 -shl $hostBits)
    for([uint32]$n=1;$n -lt ($count-1);$n++){
        [uint32]$value=[uint32]$item.network + $n
        $candidateBytes=[byte[]]@(($value -shr 24) -band 255,($value -shr 16) -band 255,($value -shr 8) -band 255,$value -band 255)
        $candidate=([Net.IPAddress]::new($candidateBytes)).ToString()
        $centralOpen=Test-TcpPort $candidate 8787 $ConnectTimeoutMs
        $licenseOpen=Test-TcpPort $candidate 8788 $ConnectTimeoutMs
        if(-not $centralOpen -and -not $licenseOpen){continue}
        $hostName=$candidate
        try{$hostName=[Net.Dns]::GetHostEntry($candidate).HostName}catch{}
        $centralHealthy=$false;$licenseHealthy=$false
        if($centralOpen){
            $centralHealthy=Test-TrustedHealth ('https://{0}:8787' -f $candidate) '/api/health'
            if(-not $centralHealthy -and $hostName -ne $candidate){$centralHealthy=Test-TrustedHealth ('https://{0}:8787' -f $hostName) '/api/health'}
        }
        if($licenseOpen){
            $licenseHealthy=Test-TrustedHealth ('https://{0}:8788' -f $candidate) '/health'
            if(-not $licenseHealthy -and $hostName -ne $candidate){$licenseHealthy=Test-TrustedHealth ('https://{0}:8788' -f $hostName) '/health'}
        }
        $found.Add([pscustomobject]@{
            ip=$candidate;hostname=$hostName;central_tcp=$centralOpen;central_trusted_health=$centralHealthy
            license_tcp=$licenseOpen;license_trusted_health=$licenseHealthy
            recommended_central_url=if($centralHealthy -and $hostName -ne $candidate){'https://{0}:8787' -f $hostName}elseif($centralHealthy){'https://{0}:8787' -f $candidate}else{$null}
            recommended_license_url=if($licenseHealthy -and $hostName -ne $candidate){'https://{0}:8788' -f $hostName}elseif($licenseHealthy){'https://{0}:8788' -f $candidate}else{$null}
        })
    }
}
$result=[pscustomobject]@{
    format='DTIT-LAN-SERVER-DISCOVERY';version=1;generated_utc=[DateTimeOffset]::UtcNow.ToString('o')
    scanned_prefixes=@($prefixes | ForEach-Object {$_.key});servers=@($found);discovered_count=$found.Count
    note='TCP presence is discovery only. Health is verified only when HTTPS certificate validation succeeds and the expected health payload is returned. No certificate validation is bypassed.'
}
$json=$result|ConvertTo-Json -Depth 6
Write-Output $json
if($ReportPath){
    $destination=[IO.Path]::GetFullPath($ReportPath)
    if(Test-Path -LiteralPath $destination){throw ('Report already exists: {0}' -f $destination)}
    $parent=Split-Path -Parent $destination
    if(!(Test-Path -LiteralPath $parent -PathType Container)){New-Item -ItemType Directory -Force -Path $parent|Out-Null}
    [IO.File]::WriteAllText($destination,$json,[Text.UTF8Encoding]::new($false))
}
if($found.Count -eq 0){Write-Warning 'No DTIT Central/License endpoint was discovered on the detected local subnets.'}