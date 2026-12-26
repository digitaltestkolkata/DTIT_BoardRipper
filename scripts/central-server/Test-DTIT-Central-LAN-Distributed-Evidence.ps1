[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$aggregator = Join-Path $PSScriptRoot 'Measure-DTIT-Central-LAN-Distributed-Evidence.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ("DTIT-LAN-Evidence-Test-" + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
$passed = 0
$failed = 0
function New-Fixture {
    param([string]$Directory,[string]$Client,[string]$Machine,[string]$Target='https://central.test:8787',[string]$Generated='2026-12-26T10:00:00Z',[int]$Success=2,[int]$Failure=0,[int]$ReportedTotal=2)
    New-Item -ItemType Directory -Force -Path $Directory | Out-Null
    $requests = @()
    for ($i=0; $i -lt $Success; $i++) { $requests += [pscustomobject]@{request=$i+1;endpoint='/api/central/me';status=200;latency_ms=10.0;error=$null} }
    for ($i=0; $i -lt $Failure; $i++) { $requests += [pscustomobject]@{request=$Success+$i+1;endpoint='/api/central/me';status=503;latency_ms=20.0;error='HttpStatus'} }
    $total=$Success+$Failure
    $percent=if($total -gt 0){100.0*$Failure/$total}else{0.0}
    $obj=[pscustomobject]@{test_type='single_physical_client';concurrent_workers=1;target=$Target;client_id=$Client;machine_name=$Machine;generated_utc=$Generated;total_requests=$ReportedTotal;successful_requests=$Success;failed_requests=$Failure;failure_percent=$percent;request_results=$requests}
    $obj | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $Directory "$Client.json") -Encoding utf8
}
function Assert-ExpectedFailure {
    param([string]$Name,[string]$Directory)
    try { & $aggregator -EvidenceDirectory $Directory -MinimumClients 2 -MaxFailurePercent 50 -MaxEvidenceWindowHours 2 | Out-Null; throw "Expected failure did not occur: $Name" }
    catch { if ($_.Exception.Message -like "Expected failure did not occur*") { throw }; $script:passed++ }
}
try {
    $valid=Join-Path $root 'valid'
    New-Fixture $valid 'PC01' 'PC01'
    New-Fixture $valid 'PC02' 'PC02' -Generated '2026-12-26T10:30:00Z' -Success 1 -Failure 1
    $report=Join-Path $root 'valid-report.json'
    & $aggregator -EvidenceDirectory $valid -MinimumClients 2 -MaxFailurePercent 25 -ReportPath $report | Out-Null
    $result=Get-Content $report -Raw | ConvertFrom-Json
    if ($result.distinct_physical_machines -ne 2 -or $result.total_requests -ne 4 -or $result.failed_requests -ne 1 -or $result.failure_percent -ne 25 -or -not $result.acceptance_pass) { throw 'Valid evidence aggregate values are incorrect.' }
    $passed++

    $duplicate=Join-Path $root 'duplicate'
    New-Fixture $duplicate 'PC01' 'PC01'
    New-Fixture $duplicate 'PC02' 'PC01'
    Assert-ExpectedFailure 'duplicate physical machine' $duplicate

    $mixed=Join-Path $root 'mixed'
    New-Fixture $mixed 'PC01' 'PC01'
    New-Fixture $mixed 'PC02' 'PC02' -Target 'https://other.test:8787'
    Assert-ExpectedFailure 'mixed target' $mixed

    $counters=Join-Path $root 'counters'
    New-Fixture $counters 'PC01' 'PC01' -ReportedTotal 3
    New-Fixture $counters 'PC02' 'PC02'
    Assert-ExpectedFailure 'request counter mismatch' $counters

    $time=Join-Path $root 'time'
    New-Fixture $time 'PC01' 'PC01' -Generated '2026-12-26T06:00:00Z'
    New-Fixture $time 'PC02' 'PC02' -Generated '2026-12-26T10:00:00Z'
    Assert-ExpectedFailure 'evidence time window' $time

    Write-Host "Distributed LAN evidence tests passed: $passed"
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
