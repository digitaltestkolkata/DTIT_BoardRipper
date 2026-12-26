[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
$verifier = Join-Path $PSScriptRoot 'Test-DTIT-License-Server-Backup.ps1'
$root = Join-Path ([IO.Path]::GetTempPath()) ('DTIT-License-Envelope-Fixtures-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $root | Out-Null
$passed = 0
function Assert-Rejected {
    param([string]$Name,[byte[]]$Bytes)
    $path = Join-Path $root ($Name + '.dtlsb')
    [IO.File]::WriteAllBytes($path,$Bytes)
    try {
        & $verifier -BackupPath $path 2>&1 | Out-Null
        throw "Expected envelope rejection: $Name"
    } catch {
        if ($_.Exception.Message -like 'Expected envelope rejection*') { throw }
        Write-Host "PASS rejected envelope: $Name"
        $script:passed++
    }
}
try {
    # Invalid magic must be rejected before passphrase input.
    $badMagic = New-Object byte[] 88
    [Array]::Copy([Text.Encoding]::ASCII.GetBytes('NOTDTIT!'),$badMagic,8)
    Assert-Rejected 'invalid-magic' $badMagic

    # A valid magic with insufficient header/body must be rejected before passphrase input.
    $truncated = New-Object byte[] 64
    [Array]::Copy([Text.Encoding]::ASCII.GetBytes('DTITLSB1'),$truncated,8)
    Assert-Rejected 'truncated-envelope' $truncated

    # Ciphertext length must be positive and a multiple of the AES block size.
    $badLength = New-Object byte[] 89
    [Array]::Copy([Text.Encoding]::ASCII.GetBytes('DTITLSB1'),$badLength,8)
    Assert-Rejected 'invalid-ciphertext-length' $badLength

    Write-Host "License backup envelope fixture tests passed: $passed"
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}