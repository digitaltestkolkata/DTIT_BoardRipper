$ErrorActionPreference = 'Stop'
$sourceRoot = $PSScriptRoot
$work = Join-Path $env:TEMP ('DTIT-Coordinated-Recovery-Fixtures-' + [guid]::NewGuid().ToString('N'))
try {
    $centralDir = Join-Path $work 'central-server'
    $licenseDir = Join-Path $work 'license-server'
    New-Item -ItemType Directory -Force -Path $centralDir,$licenseDir | Out-Null
    Copy-Item -LiteralPath (Join-Path $sourceRoot 'Test-DTIT-Coordinated-Recovery.ps1') -Destination $centralDir
    $centralVerifier = @'
param([string]$BackupPath)
if ($env:DTIT_FIXTURE_CENTRAL_INVALID -eq '1') { @{manifest_valid=$false;central_auth_database_present=$true} | ConvertTo-Json -Compress; exit 0 }
@{manifest_valid=$true;central_auth_database_present=$true;created_utc='2026-12-26T10:00:00Z';archive_sha256=('a'*64);file_count=4;database_file_count=1;vault_file_count=2;central_tls_certificate_present=$true;central_tls_private_key_present=$true} | ConvertTo-Json -Compress
'@
    $licenseVerifier = @'
param([string]$BackupPath)
if ($env:DTIT_FIXTURE_LICENSE_INVALID -eq '1') { @{integrity_verified=$false;license_database_present=$true;signing_identity_verified=$true;tls_certificate_present=$true;tls_private_key_present=$true} | ConvertTo-Json -Compress; exit 0 }
@{integrity_verified=$true;license_database_present=$true;signing_identity_verified=$true;tls_certificate_present=$true;tls_private_key_present=$true;created_utc='2026-12-26T10:05:00Z';archive_sha256=('b'*64);file_count=5;expanded_bytes=4096} | ConvertTo-Json -Compress
'@
    Set-Content -LiteralPath (Join-Path $centralDir 'Test-DTIT-Central-Backup.ps1') -Value $centralVerifier
    Set-Content -LiteralPath (Join-Path $licenseDir 'Test-DTIT-License-Server-Backup.ps1') -Value $licenseVerifier
    $central = Join-Path $work 'central.zip'; $license = Join-Path $work 'license.dtit'
    [IO.File]::WriteAllText($central,'fixture-central'); [IO.File]::WriteAllText($license,'fixture-license')
    $plan = Join-Path $work 'evidence/recovery-plan.json'
    $script = Join-Path $centralDir 'Test-DTIT-Coordinated-Recovery.ps1'
    $env:DTIT_FIXTURE_CENTRAL_INVALID = '0'; $env:DTIT_FIXTURE_LICENSE_INVALID = '0'
    & $script -CentralBackupPath $central -LicenseBackupPath $license -RecoveryPlanPath $plan
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $plan)) { throw 'Coordinated recovery fixture did not produce its preflight plan.' }
    $result = Get-Content -LiteralPath $plan -Raw | ConvertFrom-Json
    if ($result.preflight_status -ne 'PASS' -or $result.recovery_semantics -ne 'SEQUENTIAL_NOT_ATOMIC' -or $result.automatic_restore_performed -ne $false) { throw 'Recovery plan overstated its execution or atomicity guarantees.' }
    if ([Math]::Abs([double]$result.backup_timestamp_skew_seconds - 300) -gt 0.1) { throw 'Recovery plan timestamp skew calculation is incorrect.' }
    try { & $script -CentralBackupPath $central -LicenseBackupPath $central -RecoveryPlanPath (Join-Path $work 'same.json'); throw 'Same-archive guard did not reject the input.' } catch { if ($_.Exception.Message -notmatch 'separate archives') { throw } }
    try { & $script -CentralBackupPath $central -LicenseBackupPath $license -RecoveryPlanPath $plan; throw 'Existing-plan overwrite guard did not reject the input.' } catch { if ($_.Exception.Message -notmatch 'already exists') { throw } }
    $badPlan = Join-Path $work 'bad-central.json'; $env:DTIT_FIXTURE_CENTRAL_INVALID = '1'
    try { & $script -CentralBackupPath $central -LicenseBackupPath $license -RecoveryPlanPath $badPlan; throw 'Invalid Central backup was not rejected.' } catch { if ($_.Exception.Message -notmatch 'missing a valid manifest') { throw } }
    if (Test-Path -LiteralPath $badPlan) { throw 'Invalid Central preflight unexpectedly wrote a recovery plan.' }
    $env:DTIT_FIXTURE_CENTRAL_INVALID = '0'; $env:DTIT_FIXTURE_LICENSE_INVALID = '1'
    $badPlan = Join-Path $work 'bad-license.json'
    try { & $script -CentralBackupPath $central -LicenseBackupPath $license -RecoveryPlanPath $badPlan; throw 'Invalid License backup was not rejected.' } catch { if ($_.Exception.Message -notmatch 'missing verified database') { throw } }
    if (Test-Path -LiteralPath $badPlan) { throw 'Invalid License preflight unexpectedly wrote a recovery plan.' }
    Write-Host 'PASS: coordinated recovery preflight fixtures (valid plan, skew, same archive, overwrite, invalid Central, invalid License).' -ForegroundColor Green
}
finally {
    Remove-Item Env:DTIT_FIXTURE_CENTRAL_INVALID -ErrorAction SilentlyContinue
    Remove-Item Env:DTIT_FIXTURE_LICENSE_INVALID -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
