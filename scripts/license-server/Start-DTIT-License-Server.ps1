$ErrorActionPreference = 'Stop'
$InstallRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$DataRoot = Join-Path $env:ProgramData 'DTIT\License'
$LogRoot = Join-Path $DataRoot 'Logs'
$PidFile = Join-Path $DataRoot 'license-server.pid'
$Exe = Join-Path $InstallRoot 'license-server.exe'
$PrivateKey = Join-Path $DataRoot 'signing-private.key'
$Cert = Join-Path $DataRoot 'license-server.crt'
$TlsKey = Join-Path $DataRoot 'license-server-tls.key'
New-Item -ItemType Directory -Force -Path $DataRoot,$LogRoot | Out-Null
if (-not (Test-Path $Exe)) { throw "License Server executable missing: $Exe" }
if (-not (Test-Path $PrivateKey)) { throw "Signing key missing. Run the License Server first-time setup." }
if (-not (Test-Path $Cert) -or -not (Test-Path $TlsKey)) { throw "TLS certificate/key missing. Complete certificate setup before starting." }
foreach ($secretPath in @($PrivateKey,$TlsKey)) {
    $acl = Get-Acl $secretPath
    $allowed = @($acl.Access | Where-Object { $_.AccessControlType -eq 'Allow' } | ForEach-Object { $_.IdentityReference.Value })
    if (-not ($allowed -match 'SYSTEM') -or -not ($allowed -match 'BUILTIN\\Administrators')) {
        throw "Private key ACL is not restricted: $secretPath. Run Initialize-DTIT-License-Server.ps1 as Administrator."
    }
}
function Test-LicenseHealth {
    $health = & curl.exe --silent --show-error --max-time 3 --cacert $Cert 'https://127.0.0.1:8788/health' 2>$null
    return ($LASTEXITCODE -eq 0 -and $health -match '"status"\s*:\s*"ok"')
}
function Get-ExpectedLicenseProcesses {
    return @(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object {
        [string]::Equals([string]$_.ExecutablePath,[string]$Exe,[System.StringComparison]::OrdinalIgnoreCase)
    })
}
# Idempotent start: adopt an existing verified DTIT process instead of reporting a
# false duplicate-start error. Never trust a PID alone; confirm its executable path.
if (Test-Path -LiteralPath $PidFile) {
    $old = 0
    [void][int]::TryParse((Get-Content -Raw $PidFile),[ref]$old)
    if ($old -gt 0) {
        $oldProcess = Get-CimInstance Win32_Process -Filter "ProcessId=$old" -ErrorAction SilentlyContinue
        if ($oldProcess -and [string]::Equals([string]$oldProcess.ExecutablePath,[string]$Exe,[System.StringComparison]::OrdinalIgnoreCase)) {
            if (Test-LicenseHealth) {
                Write-Host "DTIT License Server is already healthy on HTTPS port 8788 (PID $old)." -ForegroundColor Green
                exit 0
            }
            throw "DTIT License Server process $old exists but HTTPS health check failed. Review $LogRoot\license-server-error.log; no duplicate process was started."
        }
    }
    # Stale PID file or PID reused by another executable: safe to discard the PID
    # record, but never stop the unrelated process.
    Remove-Item -LiteralPath $PidFile -Force -ErrorAction SilentlyContinue
}
$existing = Get-ExpectedLicenseProcesses
if ($existing.Count -gt 1) {
    throw "Multiple DTIT License Server processes were found ($($existing.ProcessId -join ', ')). Stop duplicate instances before continuing."
}
if ($existing.Count -eq 1) {
    $existingPid = [int]$existing[0].ProcessId
    if (Test-LicenseHealth) {
        Set-Content -LiteralPath $PidFile -Value $existingPid -NoNewline
        Write-Host "DTIT License Server is already healthy on HTTPS port 8788 (PID $existingPid); PID tracking repaired." -ForegroundColor Green
        exit 0
    }
    throw "DTIT License Server process $existingPid exists but HTTPS health check failed. Review $LogRoot\license-server-error.log; no duplicate process was started."
}
$env:DTIT_LICENSE_ADDR = '0.0.0.0:8788'
$env:DTIT_LICENSE_DB = Join-Path $DataRoot 'dtit-licenses.db'
$env:DTIT_LICENSE_SIGNING_KEY_FILE = $PrivateKey
$env:DTIT_LICENSE_TLS_CERT = $Cert
$env:DTIT_LICENSE_TLS_KEY = $TlsKey
$stdout = Join-Path $LogRoot 'license-server.log'
$stderr = Join-Path $LogRoot 'license-server-error.log'
$p = Start-Process -FilePath $Exe -WorkingDirectory $InstallRoot -WindowStyle Hidden -PassThru -RedirectStandardOutput $stdout -RedirectStandardError $stderr
Set-Content -Path $PidFile -Value $p.Id -NoNewline
$ok = $false
for ($i=0; $i -lt 20; $i++) {
    Start-Sleep -Seconds 1
    if (-not (Get-Process -Id $p.Id -ErrorAction SilentlyContinue)) { break }
    $health = & curl.exe --silent --show-error --max-time 2 --cacert $Cert 'https://127.0.0.1:8788/health' 2>$null
    if ($LASTEXITCODE -eq 0 -and $health -match '"status"\s*:\s*"ok"') { $ok=$true; break }
}
if (-not $ok) {
    if (Get-Process -Id $p.Id -ErrorAction SilentlyContinue) { Stop-Process -Id $p.Id -Force }
    Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
    throw "License Server HTTPS health check failed. Review $stderr"
}
Write-Host "DTIT License Server is healthy on HTTPS port 8788 (PID $($p.Id))." -ForegroundColor Green
