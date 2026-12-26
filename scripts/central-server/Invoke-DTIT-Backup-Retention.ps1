param(
    [Parameter(Mandatory=$true)][ValidateSet('Central','License')][string]$ArchiveType,
    [Parameter(Mandatory=$true)][string]$BackupDirectory,
    [ValidateRange(1,100)][int]$KeepCount = 5,
    [ValidateRange(1,3650)][int]$MinimumAgeDays = 30,
    [switch]$Apply
)
$ErrorActionPreference = 'Stop'
$directory = (Resolve-Path -LiteralPath $BackupDirectory).Path
if (-not (Test-Path -LiteralPath $directory -PathType Container)) { throw 'BackupDirectory must be an existing directory.' }
$scriptRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
if ($ArchiveType -eq 'Central') {
    $pattern = '*Central*Backup*.zip'
    $verifier = Join-Path $scriptRoot 'Test-DTIT-Central-Backup.ps1'
} else {
    $pattern = '*.dtitlicensebackup'
    $verifier = Join-Path (Split-Path -Parent $scriptRoot) 'license-server\Test-DTIT-License-Server-Backup.ps1'
}
if (-not (Test-Path -LiteralPath $verifier -PathType Leaf)) { throw "Backup verifier missing: $verifier" }
$files = @(Get-ChildItem -LiteralPath $directory -File -Filter $pattern | Sort-Object LastWriteTimeUtc -Descending)
if ($files.Count -eq 0) { throw "No $ArchiveType backup archives matched '$pattern' in $directory." }
if ($files.Count -gt 1000) { throw 'More than 1000 candidate archives found; narrow the backup directory before pruning.' }

# Verify every candidate before computing or deleting anything. Any bad archive
# aborts the entire retention operation; corrupted backups are never auto-pruned.
$verified = [System.Collections.Generic.List[object]]::new()
foreach ($file in $files) {
    Write-Host "Verifying $($file.Name) ..." -ForegroundColor Cyan
    if ($ArchiveType -eq 'Central') {
        $resultLines = @(& $verifier -BackupPath $file.FullName)
    } else {
        # The verifier securely prompts for the passphrase. No password is
        # accepted on the command line or written to a retention log.
        $resultLines = @(& $verifier -BackupPath $file.FullName)
    }
    if ($LASTEXITCODE -ne 0) { throw "Verifier failed for $($file.Name). No archive was deleted." }
    $jsonLine = @($resultLines | Where-Object { ([string]$_).TrimStart().StartsWith('{') })[-1]
    if ([string]::IsNullOrWhiteSpace([string]$jsonLine)) { throw "Verifier returned no JSON result for $($file.Name). No archive was deleted." }
    try { $result = [string]$jsonLine | ConvertFrom-Json -ErrorAction Stop }
    catch { throw "Verifier output was invalid for $($file.Name). No archive was deleted." }
    if ($ArchiveType -eq 'Central') {
        if (-not $result.manifest_valid -or -not $result.central_auth_database_present) { throw "Central backup is not eligible for retention: $($file.Name)" }
    } else {
        if (-not $result.integrity_verified -or -not $result.license_database_present -or -not $result.signing_identity_verified) {
            throw "License backup is not eligible for retention: $($file.Name)"
        }
    }
    $verified.Add([pscustomobject]@{ File=$file; Verified=$true; ArchiveSha256=[string]$result.archive_sha256 })
}
$cutoff = [DateTime]::UtcNow.AddDays(-$MinimumAgeDays)
$prune = [System.Collections.Generic.List[object]]::new()
for ($i=$KeepCount; $i -lt $verified.Count; $i++) {
    $item = $verified[$i]
    if ($item.File.LastWriteTimeUtc -lt $cutoff) { $prune.Add($item) }
}
Write-Host "Retention review: type=$ArchiveType total=$($verified.Count) keep-newest=$KeepCount minimum-age-days=$MinimumAgeDays eligible-for-prune=$($prune.Count)" -ForegroundColor Yellow
foreach ($item in $prune) {
    Write-Host ("{0} | {1} bytes | {2:u} | SHA-256 {3}" -f $item.File.Name,$item.File.Length,$item.File.LastWriteTimeUtc,$item.ArchiveSha256)
}
if (-not $Apply) {
    Write-Host 'DRY RUN ONLY. No files were deleted. Re-run with -Apply after reviewing the list.' -ForegroundColor Green
    return
}
if ($prune.Count -eq 0) { Write-Host 'No archives meet both the keep-count and minimum-age prune rules.' -ForegroundColor Green; return }
$confirmation = Read-Host "Type DELETE $($prune.Count) VERIFIED $ArchiveType BACKUPS to continue"
if ($confirmation -cne "DELETE $($prune.Count) VERIFIED $ArchiveType BACKUPS") { throw 'Retention deletion was not confirmed. No files were deleted.' }
# Re-check file identity immediately before deletion to reduce race/TOCTOU risk.
foreach ($item in $prune) {
    $current = Get-Item -LiteralPath $item.File.FullName -ErrorAction Stop
    if ($current.Length -ne $item.File.Length -or $current.LastWriteTimeUtc -ne $item.File.LastWriteTimeUtc) {
        throw "Archive changed after verification; retention stopped before deleting it: $($item.File.Name)"
    }
}
foreach ($item in $prune) {
    Remove-Item -LiteralPath $item.File.FullName -Force
    Write-Host "Deleted verified old backup: $($item.File.Name)" -ForegroundColor DarkYellow
}
Write-Host "Retention completed. Deleted $($prune.Count) verified old $ArchiveType backup(s)." -ForegroundColor Green
