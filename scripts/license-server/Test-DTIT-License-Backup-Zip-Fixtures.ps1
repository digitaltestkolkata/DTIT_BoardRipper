[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$validator = Join-Path $PSScriptRoot 'Assert-DTIT-License-Backup-Zip.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('DTIT-License-Zip-Fixtures-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
$passed = 0
function New-FixtureZip {
    param([string]$Name,[string[]]$Entries,[switch]$Symlink)
    $path = Join-Path $root ($Name + '.zip')
    $stream = [IO.File]::Open($path,[IO.FileMode]::CreateNew)
    try {
        $zip = [IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Create,$false)
        try {
            foreach ($entryName in $Entries) {
                $entry = $zip.CreateEntry($entryName)
                if ($Symlink -and $entryName -eq 'License/link') { $entry.ExternalAttributes = (0xA000 -shl 16) }
                if (-not $entryName.EndsWith('/')) {
                    $writer = [IO.StreamWriter]::new($entry.Open())
                    try { $writer.Write('fixture') } finally { $writer.Dispose() }
                }
            }
        } finally { $zip.Dispose() }
    } finally { $stream.Dispose() }
    return $path
}
function Assert-Rejected {
    param([string]$Name,[string]$ZipPath)
    try {
        & $validator -ZipPath $ZipPath | Out-Null
        throw "Expected ZIP rejection: $Name"
    } catch {
        if ($_.Exception.Message -like 'Expected ZIP rejection*') { throw }
        Write-Host "PASS rejected: $Name"
        $script:passed++
    }
}
try {
    Add-Type -AssemblyName System.IO.Compression
    $valid = New-FixtureZip 'valid' @('License/','License/backup-manifest.json','License/dtit-licenses.db')
    $result = & $validator -ZipPath $valid
    if (-not $result.valid -or $result.entry_count -ne 3) { throw 'Valid ZIP fixture was not accepted.' }
    Write-Host 'PASS accepted: valid License ZIP'
    $passed++

    Assert-Rejected 'path traversal' (New-FixtureZip 'traversal' @('License/backup-manifest.json','License/../escape.txt'))
    Assert-Rejected 'absolute path' (New-FixtureZip 'absolute' @('License/backup-manifest.json','/outside.txt'))
    Assert-Rejected 'unexpected root' (New-FixtureZip 'unexpected-root' @('Other/backup-manifest.json'))
    Assert-Rejected 'missing manifest' (New-FixtureZip 'missing-manifest' @('License/data.db'))
    Assert-Rejected 'duplicate entry' (New-FixtureZip 'duplicate' @('License/backup-manifest.json','License/data.db','License/DATA.DB'))
    Assert-Rejected 'backslash path' (New-FixtureZip 'backslash' @('License/backup-manifest.json','License\..\escape.txt'))
    Assert-Rejected 'symbolic link' (New-FixtureZip 'symlink' @('License/backup-manifest.json','License/link') -Symlink)

    Write-Host "License ZIP fixture tests passed: $passed"
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}