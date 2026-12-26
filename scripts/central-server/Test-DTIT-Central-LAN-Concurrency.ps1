[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidatePattern('^https://')][string]$BaseUrl,
    [ValidateRange(1,200)][int]$Concurrency = 50,
    [ValidateRange(1,100)][int]$RequestsPerClient = 5,
    [ValidateRange(1,60)][int]$TimeoutSeconds = 30,
    [ValidateRange(0,100)][double]$MaxFailurePercent = 1,
    [ValidateLength(1,64)][string]$ClientId = $env:COMPUTERNAME,
    [string]$EvidencePath
)
$ErrorActionPreference = 'Stop'
$base = $BaseUrl.TrimEnd('/')
$loginUri = "$base/api/central/login"

if ($Concurrency -gt 1) { Write-Warning 'This run uses simulated workers on ONE LAN workstation; it does not prove separate physical LAN clients.' } else { Write-Host 'Distributed-client mode: one authenticated worker on this physical workstation.' }
Write-Warning 'Use only against a maintenance-approved test/staging Central Server. Requests are authenticated as the supplied Super Admin and read bounded telemetry only.'
$confirmation = Read-Host "Type RUN READ-ONLY LOAD TEST to continue against $base"
if ($confirmation -cne 'RUN READ-ONLY LOAD TEST') { throw 'Load test cancelled. No requests were sent.' }

$username = Read-Host 'Super Admin username'
$securePassword = Read-Host 'Super Admin password' -AsSecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
$password = $null
$token = $null
try {
    $password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    $loginBody = @{ username=$username; password=$password } | ConvertTo-Json -Compress
    $login = Invoke-RestMethod -Uri $loginUri -Method Post -ContentType 'application/json' -Body $loginBody -TimeoutSec $TimeoutSeconds
    $token = [string]$login.token
    if ([string]::IsNullOrWhiteSpace($token)) { throw 'Login response did not contain a bearer token.' }
}
finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    $password = $null
    $loginBody = $null
    $securePassword.Dispose()
}
$headers = @{ Authorization = "Bearer $token"; Accept='application/json' }
$token = $null

$endpoints = @(
    '/api/central/me',
    '/api/central/sessions?limit=10&offset=0',
    '/api/central/security',
    '/api/central/audit?limit=10&offset=0'
)
$endpointList = $endpoints
$started = [DateTimeOffset]::UtcNow
$results = @(1..$Concurrency | ForEach-Object -Parallel {
    $clientId = $_
    $items = [System.Collections.Generic.List[object]]::new()
    for ($requestNumber=1; $requestNumber -le $using:RequestsPerClient; $requestNumber++) {
        $endpointList = $using:endpointList
        $path = $endpointList[($requestNumber - 1) % $endpointList.Count]
        $watch = [Diagnostics.Stopwatch]::StartNew()
        try {
            $response = Invoke-WebRequest -Uri ($using:base + $path) -Method Get -Headers $using:headers -TimeoutSec $using:TimeoutSeconds -MaximumRedirection 0 -SkipHttpErrorCheck
            $watch.Stop()
            $items.Add([pscustomobject]@{
                client=$clientId; request=$requestNumber; endpoint=$path
                status=[int]$response.StatusCode; latency_ms=[Math]::Round($watch.Elapsed.TotalMilliseconds,2)
                error=$null
            })
        } catch {
            $watch.Stop()
            $items.Add([pscustomobject]@{
                client=$clientId; request=$requestNumber; endpoint=$path
                status=0; latency_ms=[Math]::Round($watch.Elapsed.TotalMilliseconds,2)
                error=$_.Exception.GetType().Name
            })
        }
    }
    $items
} -ThrottleLimit $Concurrency)
$headers = $null
$login = $null
$elapsed = ([DateTimeOffset]::UtcNow - $started).TotalSeconds
$success = @($results | Where-Object { $_.status -ge 200 -and $_.status -lt 300 })
$failed = @($results | Where-Object { $_.status -lt 200 -or $_.status -ge 300 })
$latencies = @($results | Where-Object { $_.status -ge 200 -and $_.status -lt 300 } | ForEach-Object { [double]$_.latency_ms } | Sort-Object)
$p50 = 0.0; $p95 = 0.0; $max = 0.0
if ($latencies.Count -gt 0) {
    $p50 = $latencies[[Math]::Min($latencies.Count-1,[Math]::Floor(($latencies.Count-1)*0.50))]
    $p95 = $latencies[[Math]::Min($latencies.Count-1,[Math]::Ceiling(($latencies.Count-1)*0.95))]
    $max = $latencies[-1]
}
$failurePercent = if ($results.Count) { 100.0 * $failed.Count / $results.Count } else { 100.0 }
$summary = [pscustomobject]@{
    target = $base
    test_type = if ($Concurrency -eq 1) { 'single_physical_client' } else { 'single_workstation_simulated_concurrency' }
    client_id = $ClientId
    machine_name = $env:COMPUTERNAME
    generated_utc = [DateTimeOffset]::UtcNow.ToString('o')
    concurrent_workers = $Concurrency
    requests_per_worker = $RequestsPerClient
    total_requests = $results.Count
    successful_requests = $success.Count
    failed_requests = $failed.Count
    failure_percent = [Math]::Round($failurePercent,2)
    elapsed_seconds = [Math]::Round($elapsed,2)
    requests_per_second = if ($elapsed -gt 0) { [Math]::Round($results.Count/$elapsed,2) } else { 0 }
    latency_p50_ms = [Math]::Round($p50,2)
    latency_p95_ms = [Math]::Round($p95,2)
    latency_max_ms = [Math]::Round($max,2)
    status_counts = @($results | Group-Object status | ForEach-Object { [pscustomobject]@{status=$_.Name;count=$_.Count} })
    note = if ($Concurrency -eq 1) { 'One physical workstation client; combine evidence from at least 50 distinct LAN PCs for distributed acceptance.' } else { 'Synthetic workers from one workstation; not a 50-device LAN acceptance test.' }
    request_results = @($results | ForEach-Object { [pscustomobject]@{request=$_.request;endpoint=$_.endpoint;status=$_.status;latency_ms=$_.latency_ms;error=$_.error} })
}
$summary | Select-Object * -ExcludeProperty request_results | Format-List
if (-not [string]::IsNullOrWhiteSpace($EvidencePath)) {
    $evidence = [IO.Path]::GetFullPath($EvidencePath)
    if (Test-Path -LiteralPath $evidence) { throw "Evidence file already exists; refusing to overwrite: $evidence" }
    $evidenceParent = Split-Path -Parent $evidence
    if (-not (Test-Path -LiteralPath $evidenceParent -PathType Container)) { New-Item -ItemType Directory -Force -Path $evidenceParent | Out-Null }
    $json = $summary | ConvertTo-Json -Depth 8
    $stream = [IO.File]::Open($evidence,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $bytes = [Text.UTF8Encoding]::new($false).GetBytes($json); $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
    Write-Host "Redacted client evidence written: $evidence" -ForegroundColor Green
}
if ($failed.Count -gt 0) {
    Write-Warning 'Failed request details (no tokens or response bodies are displayed):'
    $failed | Select-Object -First 20 client,request,endpoint,status,error | Format-Table -AutoSize
}
if ($failurePercent -gt $MaxFailurePercent) { throw "Failure rate $([Math]::Round($failurePercent,2))% exceeded configured maximum $MaxFailurePercent%. Review server logs and repeat only after remediation." }
Write-Host 'Simulated concurrency test completed within the configured failure threshold.' -ForegroundColor Green
