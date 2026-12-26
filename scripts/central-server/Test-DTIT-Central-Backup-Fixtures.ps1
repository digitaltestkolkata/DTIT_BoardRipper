[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$verifier = Join-Path $PSScriptRoot 'Test-DTIT-Central-Backup.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('DTIT-Central-Backup-Fixtures-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
$passed = 0
function New-Archive {
    param([string]$Name,[string]$RelativePath='central-auth.db',[string]$Content='fixture-db',[switch]$TamperHash,[switch]$OmitAuth)
    $source = Join-Path $root ($Name + '-source')
    $central = Join-Path $source 'Central'
    New-Item -ItemType Directory -Force -Path $central | Out-Null
    $files = @()
    if (-not $OmitAuth) {
        $filePath = Join-Path $central ($RelativePath.Replace('/','\'))
        $parent = Split-Path -Parent $filePath
        if (-not (Test-Path $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
        [IO.File]::WriteAllText($filePath,$Content,[Text.UTF8Encoding]::new($false))
        $hash = (Get-FileHash -LiteralPath $filePath -Algorithm SHA256).Hash
        $length = (Get-Item -LiteralPath $filePath).Length
        if ($TamperHash) { $hash = ('0' * 64) }
        $files += [pscustomobject]@{path=$RelativePath;sha256=$hash;length=$length}
    }
    $manifest = [pscustomobject]@{format='DTIT-CENTRAL-BACKUP';version=1;created_utc=[DateTime]::UtcNow.ToString('o');files=$files}
    $manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $central 'backup-manifest.json') -Encoding utf8
    $archive = Join-Path $root ($Name + '.zip')
    Compress-Archive -LiteralPath $central -DestinationPath $archive -CompressionLevel NoCompression
    return $archive
}
function Assert-Rejected {
    param([string]$Name,[string]$Archive)
    try {
        & $verifier -BackupPath $Archive | Out-Null
        throw "Expected verifier rejection: $Name"
    } catch {
        if ($_.Exception.Message -like 'Expected verifier rejection*') { throw }
        Write-Host "PASS rejected: $Name"
        $script:passed++
    }
}
try {
    $valid = New-Archive -Name 'valid'
    $output = @(& $verifier -BackupPath $valid)
    $result = [string]$output[-1] | ConvertFrom-Json
    if (-not $result.manifest_valid -or -not $result.central_auth_database_present -or $result.file_count -ne 1) {
        throw 'Valid fixture did not pass with expected metadata.'
    }
    Write-Host 'PASS accepted: valid Central backup fixture'
    $passed++

    $tampered = New-Archive -Name 'tampered' -TamperHash
    Assert-Rejected 'SHA-256 mismatch' $tampered

    $unsafe = New-Archive -Name 'unsafe' -RelativePath '../outside.db'
    Assert-Rejected 'manifest path traversal' $unsafe

    $missing = New-Archive -Name 'missing-auth' -OmitAuth
    Assert-Rejected 'missing central-auth.db' $missing

    Write-Host "Central backup fixture tests passed: $passed"
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}