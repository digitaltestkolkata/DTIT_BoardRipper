param(
    [Parameter(Mandatory=$true)][string]$CentralBackupPath,
    [Parameter(Mandatory=$true)][string]$LicenseBackupPath,
    [Parameter(Mandatory=$true)][string]$RecoveryPlanPath
)
$ErrorActionPreference = 'Stop'
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$centralVerifier = Join-Path $scriptRoot 'Test-DTIT-Central-Backup.ps1'
$licenseVerifier = Join-Path (Split-Path -Parent $scriptRoot) 'license-server\Test-DTIT-License-Server-Backup.ps1'
foreach ($required in @($centralVerifier,$licenseVerifier)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Recovery verifier missing: $required" }
}
$central = (Resolve-Path -LiteralPath $CentralBackupPath).Path
$license = (Resolve-Path -LiteralPath $LicenseBackupPath).Path
$plan = [IO.Path]::GetFullPath($RecoveryPlanPath)
if ([string]::Equals($central,$license,[StringComparison]::OrdinalIgnoreCase)) { throw 'Central and License backup paths must refer to separate archives.' }
if (Test-Path -LiteralPath $plan) { throw "Recovery plan already exists; refusing to overwrite: $plan" }
$planParent = Split-Path -Parent $plan
if (-not (Test-Path -LiteralPath $planParent -PathType Container)) { New-Item -ItemType Directory -Force -Path $planParent | Out-Null }

# Both verifiers run before any service or live data is touched. The License
# verifier prompts securely for the archive passphrase; it is never stored.
$centralOutput = @(& $centralVerifier -BackupPath $central)
if ($LASTEXITCODE -ne 0) { throw 'Central backup verification failed. No recovery action was taken.' }
$centralJson = @($centralOutput | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })[-1]
try { $centralResult = [string]$centralJson | ConvertFrom-Json -ErrorAction Stop }
catch { throw 'Central backup verifier did not return its expected JSON result.' }
if (-not $centralResult.manifest_valid -or -not $centralResult.central_auth_database_present) {
    throw 'Central backup is missing a valid manifest or central-auth.db. No recovery action was taken.'
}

$licenseOutput = @(& $licenseVerifier -BackupPath $license)
if ($LASTEXITCODE -ne 0) { throw 'License backup verification failed. No recovery action was taken.' }
$licenseJson = @($licenseOutput | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) })[-1]
try { $licenseResult = [string]$licenseJson | ConvertFrom-Json -ErrorAction Stop }
catch { throw 'License backup verifier did not return its expected JSON result.' }
if (-not $licenseResult.integrity_verified -or -not $licenseResult.license_database_present -or
    -not $licenseResult.signing_identity_verified -or -not $licenseResult.tls_certificate_present -or
    -not $licenseResult.tls_private_key_present) {
    throw 'License backup is missing verified database or cryptographic identity components. No recovery action was taken.'
}

$centralTime = [DateTimeOffset]::Parse([string]$centralResult.created_utc).ToUniversalTime()
$licenseTime = [DateTimeOffset]::Parse([string]$licenseResult.created_utc).ToUniversalTime()
$skew = [Math]::Abs(($centralTime - $licenseTime).TotalSeconds)
$report = [ordered]@{
    format = 'DTIT-COORDINATED-RECOVERY-PLAN'
    version = 1
    generated_utc = [DateTimeOffset]::UtcNow.ToString('o')
    preflight_status = 'PASS'
    recovery_semantics = 'SEQUENTIAL_NOT_ATOMIC'
    automatic_restore_performed = $false
    consistency_warning = if ($skew -gt 900) { 'Backup timestamps differ by more than 15 minutes; review application activity and choose a consistent recovery point.' } else { 'Backup timestamps are within 15 minutes; this does not prove a transactionally consistent cross-service snapshot.' }
    backup_timestamp_skew_seconds = [Math]::Round($skew,3)
    central = [ordered]@{
        archive_path = $central
        archive_sha256 = [string]$centralResult.archive_sha256
        created_utc = [string]$centralResult.created_utc
        file_count = [int]$centralResult.file_count
        database_file_count = [int]$centralResult.database_file_count
        central_auth_database_present = [bool]$centralResult.central_auth_database_present
        vault_file_count = [int]$centralResult.vault_file_count
        tls_certificate_present = [bool]$centralResult.central_tls_certificate_present
        tls_private_key_present = [bool]$centralResult.central_tls_private_key_present
    }
    license = [ordered]@{
        archive_path = $license
        archive_sha256 = [string]$licenseResult.archive_sha256
        created_utc = [string]$licenseResult.created_utc
        file_count = [int]$licenseResult.file_count
        expanded_bytes = [long]$licenseResult.expanded_bytes
        signing_identity_verified = [bool]$licenseResult.signing_identity_verified
        tls_certificate_present = [bool]$licenseResult.tls_certificate_present
        tls_private_key_present = [bool]$licenseResult.tls_private_key_present
    }
    operator_steps = @(
        'Confirm both archives and their passphrase are available on the recovery host.',
        'Stop Central and License services using their existing service scripts.',
        'Restore Central using Restore-DTIT-Central.ps1 -ConfirmRestore after reviewing its own restore preview and rollback safeguards.',
        'Restore License only on a fresh, uninitialized License data root using Restore-DTIT-License-Server.ps1 -ConfirmRestore.',
        'Start and health-check both services; verify Central accounts, ACLs, Vault data, license database, signing identity and TLS identity.'
    )
    limitations = @(
        'This preflight does not stop services, mutate live data, or perform either restore.',
        'The two restores are sequential and are not an atomic cross-service transaction.',
        'The License restore is fresh-server-only and refuses to overwrite existing License identity or data.',
        'Timestamp proximity is not proof of a consistent snapshot; schedule backups during a controlled maintenance window.',
        'A separate Windows Server restore rehearsal and populated-data validation are mandatory release gates.'
    )
}
$json = $report | ConvertTo-Json -Depth 8
[IO.File]::WriteAllText($plan,$json,[Text.UTF8Encoding]::new($false))
$acl = Get-Acl -LiteralPath $plan
$acl.SetAccessRuleProtection($true,$false)
$operator = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$acl.SetOwner([Security.Principal.NTAccount]$operator)
$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($operator,'FullControl','Allow')))
$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule('BUILTIN\Administrators','FullControl','Allow')))
Set-Acl -LiteralPath $plan -AclObject $acl
Write-Host 'Central + License backup preflight PASSED. No live service or data was changed.' -ForegroundColor Green
Write-Host "Recovery plan: $plan"
Write-Host "Central SHA-256: $($centralResult.archive_sha256)"
Write-Host "License SHA-256: $($licenseResult.archive_sha256)"
Write-Host "Backup timestamp skew: $([Math]::Round($skew,1)) seconds"
Write-Host 'IMPORTANT: this is a verified recovery plan, not an atomic restore transaction.'
