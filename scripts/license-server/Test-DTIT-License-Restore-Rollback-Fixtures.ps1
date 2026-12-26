[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$rollback = Join-Path $PSScriptRoot 'Invoke-DTIT-License-Restore-Rollback.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('DTIT-License-Rollback-Fixtures-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
$passed = 0
try {
    $stopOk = Join-Path $root 'stop-ok.ps1'
    $stopFail = Join-Path $root 'stop-fail.ps1'
    Set-Content -LiteralPath $stopOk -Value '# simulated service stop success'
    Set-Content -LiteralPath $stopFail -Value "throw 'injected service stop failure'"
    $fileA = Join-Path $root 'dtit-licenses.db'
    $fileB = Join-Path $root 'signing-private.key'
    Set-Content -LiteralPath $fileA -Value 'new database'
    Set-Content -LiteralPath $fileB -Value 'new signing key'

    # Inject a post-install restore failure with a successful service stop.
    $result = & $rollback -DataRoot $root -InstalledFiles @($fileA,$fileB) -StopScript $stopOk
    if (-not $result.stopped -or $result.removed_count -ne 2 -or (Test-Path $fileA) -or (Test-Path $fileB)) {
        throw 'Rollback did not remove exactly the newly installed files after a confirmed stop.'
    }
    Write-Host 'PASS: injected restore failure rolls back newly installed files after service stop.'
    $passed++

    # Inject a stop failure: identity and database files must remain untouched.
    Set-Content -LiteralPath $fileA -Value 'preserve database'
    Set-Content -LiteralPath $fileB -Value 'preserve signing key'
    try {
        & $rollback -DataRoot $root -InstalledFiles @($fileA,$fileB) -StopScript $stopFail | Out-Null
        throw 'Expected rollback to fail when service stop fails.'
    } catch {
        if ($_.Exception.Message -eq 'Expected rollback to fail when service stop fails.') { throw }
        if (-not (Test-Path $fileA) -or -not (Test-Path $fileB)) { throw 'Rollback deleted files although service stop failed.' }
        Write-Host 'PASS: injected service-stop failure retains database and signing identity.'
        $passed++
    }

    # A malicious/out-of-root file path must be rejected before stop or deletion.
    $outside = Join-Path ([IO.Path]::GetTempPath()) ('DTIT-outside-' + [guid]::NewGuid().ToString('N') + '.key')
    Set-Content -LiteralPath $outside -Value 'outside'
    try {
        & $rollback -DataRoot $root -InstalledFiles @($outside) -StopScript $stopOk | Out-Null
        throw 'Expected rollback to reject an out-of-root path.'
    } catch {
        if ($_.Exception.Message -eq 'Expected rollback to reject an out-of-root path.') { throw }
        if (-not (Test-Path $outside)) { throw 'Rollback modified a file outside the License data root.' }
        Write-Host 'PASS: rollback rejects paths outside the License data root.'
        $passed++
    } finally { Remove-Item -LiteralPath $outside -Force -ErrorAction SilentlyContinue }

    Write-Host "License restore rollback fixture tests passed: $passed"
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
