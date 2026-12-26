$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
    Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $arguments
    exit 0
}

$InstallRoot = Split-Path -Parent $PSScriptRoot
$DataRoot = Join-Path $env:ProgramData 'DTIT\Central'
$Database = Join-Path $DataRoot 'central-auth.db'
$RecoveryExe = Join-Path $InstallRoot 'central-recovery.exe'
$BackupScript = Join-Path $PSScriptRoot 'Backup-DTIT-Central.ps1'
$StopScript = Join-Path $PSScriptRoot 'Stop-DTIT-Central-Server.ps1'
$StartScript = Join-Path $PSScriptRoot 'Start-DTIT-Central-Server.ps1'
$ServerExe = Join-Path $InstallRoot 'server.exe'
$stoppedByThisRun = $false
$recoverySucceeded = $false

function Test-CentralHealth {
    $health = & curl.exe -k -sS --max-time 5 'https://127.0.0.1:8787/api/health' 2>$null
    return ($LASTEXITCODE -eq 0 -and $health -match '"status"\s*:\s*"ok"')
}

try {
    if (-not (Test-Path -LiteralPath $Database -PathType Leaf)) { throw "Central database not found: $Database" }
    if (-not (Test-Path -LiteralPath $RecoveryExe -PathType Leaf)) { throw "Recovery utility is missing: $RecoveryExe. Update the Central Server installation first." }
    foreach ($required in @($BackupScript,$StopScript,$StartScript,$ServerExe)) {
        if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Required Central Server component is missing: $required" }
    }
    $existingProcesses = @(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object { [string]::Equals($_.ExecutablePath,$ServerExe,[System.StringComparison]::OrdinalIgnoreCase) })
    if ($existingProcesses.Count -gt 0 -and -not (Test-CentralHealth)) { throw 'Central Server process exists but HTTPS health is unavailable. Stop and diagnose it before creating a backup.' }
    $confirm = Read-Host 'This operation backs up Central data and replaces only the existing Super Admin password. Type RESET to continue'
    if ($confirm -cne 'RESET') { Write-Host 'Recovery cancelled. No data was changed.'; exit 0 }

    $backupDir = Join-Path $env:ProgramData 'DTIT\Backups'
    New-Item -ItemType Directory -Force -Path $backupDir | Out-Null
    $backupPath = Join-Path $backupDir ('Central-pre-superadmin-recovery-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.zip')
    & $BackupScript -DestinationPath $backupPath
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $backupPath -PathType Leaf)) { throw 'Verified Central backup did not complete; recovery was not attempted.' }

    $wasHealthy = Test-CentralHealth
    if ($wasHealthy) {
        & $StopScript
        if ($LASTEXITCODE -ne 0) { throw 'Central Server stop operation failed; recovery was not attempted.' }
        $stoppedByThisRun = $true
    }
    $running = @(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object {
        [string]::Equals($_.ExecutablePath,$ServerExe,[System.StringComparison]::OrdinalIgnoreCase)
    })
    if ($running.Count -ne 0) { throw 'Central Server process is still running. Database was not modified.' }

    $password1 = Read-Host 'New Super Admin password (12-256 characters)' -AsSecureString
    $password2 = Read-Host 'Confirm new Super Admin password' -AsSecureString
    $bstr1 = [IntPtr]::Zero
    $bstr2 = [IntPtr]::Zero
    $plain1 = $null
    $plain2 = $null
    $process = $null
    try {
        $bstr1 = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password1)
        $bstr2 = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password2)
        $plain1 = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr1)
        $plain2 = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr2)
        if ($plain1 -cne $plain2) { throw 'Password confirmation did not match.' }
        if ($plain1.Length -lt 12 -or $plain1.Length -gt 256) { throw 'Password must contain 12 to 256 characters.' }

        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $RecoveryExe
        $psi.WorkingDirectory = $InstallRoot
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $process = New-Object System.Diagnostics.Process
        $process.StartInfo = $psi
        [void]$process.Start()
        $process.StandardInput.WriteLine($plain1)
        $process.StandardInput.WriteLine($plain2)
        $process.StandardInput.Close()
        $stdout = $process.StandardOutput.ReadToEnd()
        $stderr = $process.StandardError.ReadToEnd()
        $process.WaitForExit()
        if ($process.ExitCode -ne 0) { throw ('Recovery utility failed: ' + $stderr.Trim()) }
        if ($stdout) { Write-Host $stdout.Trim() }
        $recoverySucceeded = $true
    } finally {
        if ($process) { $process.Dispose() }
        if ($bstr1 -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr1) }
        if ($bstr2 -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr2) }
        $plain1 = $null
        $plain2 = $null
        if ($password1) { $password1.Dispose() }
        if ($password2) { $password2.Dispose() }
    }

    & $StartScript
    if ($LASTEXITCODE -ne 0 -or -not (Test-CentralHealth)) { throw 'Password recovery completed, but Central Server did not pass its post-recovery HTTPS health check. Keep clients disconnected and inspect server logs.' }
    $stoppedByThisRun = $false
    Write-Host 'Super Admin password recovery and Central HTTPS health check completed.' -ForegroundColor Green
    Write-Host "Verified pre-recovery backup: $backupPath"
} catch {
    Write-Error $_.Exception.Message
    throw
} finally {
    if ($stoppedByThisRun) {
        $remaining = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue | Where-Object { [string]::Equals($_.ExecutablePath,$ServerExe,[System.StringComparison]::OrdinalIgnoreCase) })
        if ($remaining.Count -eq 0) {
            try { & $StartScript } catch { Write-Warning 'Central Server restart failed. The pre-recovery backup is preserved; inspect server logs.' }
        }
    }
}
