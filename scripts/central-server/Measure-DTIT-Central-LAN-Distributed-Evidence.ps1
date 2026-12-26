[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$EvidenceDirectory,
    [ValidateRange(2,200)][int]$MinimumClients = 50,
    [ValidateRange(0,100)][double]$MaxFailurePercent = 1,
    [ValidateRange(1,24)][int]$MaxEvidenceWindowHours = 2,
    [string]$ReportPath
)
$ErrorActionPreference = 'Stop'
$directory = (Resolve-Path -LiteralPath $EvidenceDirectory).Path
if (-not (Test-Path -LiteralPath $directory -PathType Container)) { throw 'EvidenceDirectory must be an existing directory.' }
$files = @(Get-ChildItem -LiteralPath $directory -File -Filter '*.json')
if ($files.Count -lt $MinimumClients) { throw "Only $($files.Count) evidence files found; at least $MinimumClients are required." }
$reports = [System.Collections.Generic.List[object]]::new()
$clientIds = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$machineNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$targets = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$evidenceTimes = [System.Collections.Generic.List[DateTimeOffset]]::new()
$latencies = [System.Collections.Generic.List[double]]::new()
[long]$totalRequests = 0
[long]$successfulRequests = 0
[long]$failedRequests = 0
foreach ($file in $files) {
    try { $report = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json -ErrorAction Stop }
    catch { throw "Invalid evidence JSON: $($file.Name)" }
    if ($report.test_type -ne 'single_physical_client' -or [int]$report.concurrent_workers -ne 1) { throw "Evidence is not from one physical client: $($file.Name)" }
    foreach ($required in @('target','client_id','machine_name','generated_utc','total_requests','successful_requests','failed_requests','failure_percent','request_results')) {
        if ($null -eq $report.$required) { throw "Evidence field '$required' missing in $($file.Name)" }
    }
    if ([string]::IsNullOrWhiteSpace([string]$report.client_id) -or [string]::IsNullOrWhiteSpace([string]$report.machine_name)) { throw "Client identity missing in $($file.Name)" }
    $parsedTime = [DateTimeOffset]::MinValue
    if (-not [DateTimeOffset]::TryParse([string]$report.generated_utc,[ref]$parsedTime)) { throw "Invalid generated_utc timestamp in $($file.Name)" }
    $evidenceTimes.Add($parsedTime)
    if (-not $clientIds.Add([string]$report.client_id)) { throw "Duplicate client_id: $($report.client_id)" }
    if (-not $machineNames.Add([string]$report.machine_name)) { throw "Duplicate physical machine_name: $($report.machine_name)" }
    [void]$targets.Add([string]$report.target)
    if ([int]$report.total_requests -lt 1 -or [int]$report.successful_requests -lt 0 -or [int]$report.failed_requests -lt 0 -or ([int]$report.successful_requests + [int]$report.failed_requests) -ne [int]$report.total_requests) { throw "Inconsistent request counters in $($file.Name)" }
    if (@($report.request_results).Count -ne [int]$report.total_requests) { throw "Request detail count mismatch in $($file.Name)" }
    [int]$observedSuccess = 0
    [int]$observedFailure = 0
    foreach ($request in @($report.request_results)) {
        $latency = 0.0
        $status = -1
        if (-not [double]::TryParse([string]$request.latency_ms,[ref]$latency) -or -not [int]::TryParse([string]$request.status,[ref]$status) -or $latency -lt 0 -or $status -lt 0) { throw "Invalid request measurement in $($file.Name)" }
        if ($status -ge 200 -and $status -lt 300) { $observedSuccess++; $latencies.Add($latency) } else { $observedFailure++ }
    }
    if ($observedSuccess -ne [int]$report.successful_requests -or $observedFailure -ne [int]$report.failed_requests) { throw "Request status totals do not match summary counters in $($file.Name)" }
    $expectedFailurePercent = 100.0 * $observedFailure / [int]$report.total_requests
    if ([Math]::Abs($expectedFailurePercent - [double]$report.failure_percent) -gt 0.02) { throw "failure_percent does not match request details in $($file.Name)" }
    $totalRequests += [long]$report.total_requests
    $successfulRequests += [long]$report.successful_requests
    $failedRequests += [long]$report.failed_requests
    $reports.Add([pscustomobject]@{client_id=[string]$report.client_id;machine_name=[string]$report.machine_name;generated_utc=[string]$report.generated_utc;total_requests=[int]$report.total_requests;successful_requests=[int]$report.successful_requests;failed_requests=[int]$report.failed_requests;failure_percent=[double]$report.failure_percent;evidence_file=$file.Name})
}
if ($targets.Count -ne 1) { throw "Evidence contains $($targets.Count) different targets; combine only one Central Server test run at a time." }
$timeSkew = ($evidenceTimes | Measure-Object -Maximum).Maximum - ($evidenceTimes | Measure-Object -Minimum).Minimum
if ($timeSkew.TotalHours -gt $MaxEvidenceWindowHours) { throw "Evidence time span $([Math]::Round($timeSkew.TotalHours,2))h exceeds configured maximum $MaxEvidenceWindowHours hours." }
if ($clientIds.Count -lt $MinimumClients -or $machineNames.Count -lt $MinimumClients) { throw "Need $MinimumClients distinct client IDs and physical machine names." }
$failurePercent = if ($totalRequests -gt 0) { 100.0 * $failedRequests / $totalRequests } else { 100.0 }
if ($latencies.Count -gt 0) {
    $sorted = @($latencies | Sort-Object)
    $p50 = $sorted[[Math]::Min($sorted.Count-1,[Math]::Floor(($sorted.Count-1)*0.50))]
    $p95 = $sorted[[Math]::Min($sorted.Count-1,[Math]::Ceiling(($sorted.Count-1)*0.95))]
    $max = $sorted[-1]
} else { $p50=0.0; $p95=0.0; $max=0.0 }
$result = [pscustomobject]@{
    format='DTIT-CENTRAL-DISTRIBUTED-LAN-LOAD-REPORT'
    version=1
    generated_utc=[DateTimeOffset]::UtcNow.ToString('o')
    target=@($targets)[0]
    test_type='distributed_physical_lan_clients'
    distinct_clients=$clientIds.Count
    distinct_physical_machines=$machineNames.Count
    minimum_clients_required=$MinimumClients
    max_evidence_window_hours=$MaxEvidenceWindowHours
    evidence_window_start_utc=($evidenceTimes | Measure-Object -Minimum).Minimum.ToString('o')
    evidence_window_end_utc=($evidenceTimes | Measure-Object -Maximum).Maximum.ToString('o')
    total_requests=$totalRequests
    successful_requests=$successfulRequests
    failed_requests=$failedRequests
    failure_percent=[Math]::Round($failurePercent,2)
    latency_p50_ms=[Math]::Round($p50,2)
    latency_p95_ms=[Math]::Round($p95,2)
    latency_max_ms=[Math]::Round($max,2)
    max_failure_percent=$MaxFailurePercent
    acceptance_pass=($clientIds.Count -ge $MinimumClients -and $machineNames.Count -ge $MinimumClients -and $failurePercent -le $MaxFailurePercent)
    clients=@($reports | Sort-Object machine_name)
    note='Client-side HTTP latency only. Attach server CPU, memory, network and connection metrics from the same test window before release acceptance.'
}
$result | ConvertTo-Json -Depth 8
if (-not [string]::IsNullOrWhiteSpace($ReportPath)) {
    $destination=[IO.Path]::GetFullPath($ReportPath)
    if (Test-Path -LiteralPath $destination) { throw "Report already exists; refusing to overwrite: $destination" }
    $parent=Split-Path -Parent $destination
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    $json=$result | ConvertTo-Json -Depth 8
    $stream=[IO.File]::Open($destination,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try { $bytes=[Text.UTF8Encoding]::new($false).GetBytes($json); $stream.Write($bytes,0,$bytes.Length); $stream.Flush($true) } finally { $stream.Dispose() }
    Write-Host "Distributed load report saved: $destination" -ForegroundColor Green
}
if (-not $result.acceptance_pass) { throw "Distributed LAN test did not meet acceptance: clients=$($clientIds.Count), failure=$([Math]::Round($failurePercent,2))%." }
Write-Host 'Distributed physical-client HTTP checks meet configured client-count and failure-rate thresholds.' -ForegroundColor Green
