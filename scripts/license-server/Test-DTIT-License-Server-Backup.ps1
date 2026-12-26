param([Parameter(Mandatory=$true)][string]$BackupPath)
$ErrorActionPreference = 'Stop'
$archive = (Resolve-Path -LiteralPath $BackupPath).Path
if ((Get-Item -LiteralPath $archive).Length -gt 3GB) { throw 'Encrypted License backup exceeds the 3 GB safety limit.' }

$all = [IO.File]::ReadAllBytes($archive)
if ($all.Length -lt 88 -or [Text.Encoding]::ASCII.GetString($all,0,8) -ne 'DTITLSB1') { throw 'Unsupported or truncated DTIT License backup.' }
$bodyLength = $all.Length - 32
$body = New-Object byte[] $bodyLength
[Array]::Copy($all,0,$body,0,$bodyLength)
$tag = New-Object byte[] 32
[Array]::Copy($all,$bodyLength,$tag,0,32)
$salt = New-Object byte[] 16
[Array]::Copy($all,8,$salt,0,16)
$iv = New-Object byte[] 16
[Array]::Copy($all,24,$iv,0,16)
$cipherLength = $bodyLength - 40
if ($cipherLength -le 0 -or ($cipherLength % 16) -ne 0) { throw 'Encrypted License backup has an invalid ciphertext length.' }
$cipher = New-Object byte[] $cipherLength
[Array]::Copy($all,40,$cipher,0,$cipherLength)

$securePassword = Read-Host 'Enter License Server backup passphrase' -AsSecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($securePassword)
$password = $null
try { $password = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }

$derived = $null
$aes = $null
$hmac = $null
$plain = $null
$work = Join-Path $env:TEMP ('DTIT-License-Backup-Verify-' + [guid]::NewGuid().ToString('N'))
try {
    $kdf = New-Object Security.Cryptography.Rfc2898DeriveBytes($password,$salt,250000)
    $derived = $kdf.GetBytes(64)
    $kdf.Dispose()

    $hmac = New-Object Security.Cryptography.HMACSHA256 (,$derived[32..63])
    $expectedTag = $hmac.ComputeHash($body)
    $difference = 0
    for ($i = 0; $i -lt 32; $i++) { $difference = $difference -bor ($tag[$i] -bxor $expectedTag[$i]) }
    if ($difference -ne 0) { throw 'Backup authentication failed: wrong passphrase or modified archive.' }

    $aes = [Security.Cryptography.Aes]::Create()
    $aes.KeySize = 256
    $aes.BlockSize = 128
    $aes.Mode = [Security.Cryptography.CipherMode]::CBC
    $aes.Padding = [Security.Cryptography.PaddingMode]::PKCS7
    $aes.Key = $derived[0..31]
    $aes.IV = $iv
    $decryptor = $aes.CreateDecryptor()
    try { $plain = $decryptor.TransformFinalBlock($cipher,0,$cipher.Length) }
    finally { $decryptor.Dispose() }

    New-Item -ItemType Directory -Force -Path $work | Out-Null
    $zipPath = Join-Path $work 'license.zip'
    [IO.File]::WriteAllBytes($zipPath,$plain)
    # Validate every ZIP entry before extraction: reject traversal, rooted paths,
    # duplicate names, unexpected roots, symlinks, excessive entries and expansion.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($zipPath)
    try {
        if ($zip.Entries.Count -gt 100) { throw 'License archive contains too many ZIP entries.' }
        $zipNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        [long]$zipExpandedBytes = 0
        foreach ($entry in $zip.Entries) {
            $entryName = [string]$entry.FullName
            $normalizedName = $entryName.Replace('\','/')
            if ([string]::IsNullOrWhiteSpace($entryName) -or $normalizedName.StartsWith('/') -or $normalizedName.Contains(':') -or $normalizedName -match '(^|/)\.\.(/|$)' -or $entryName.Contains('\') -or -not $normalizedName.StartsWith('License/',[StringComparison]::OrdinalIgnoreCase)) {
                throw 'License archive contains an unsafe ZIP entry path.'
            }
            if (-not $zipNames.Add($normalizedName)) { throw "License archive contains a duplicate ZIP entry: $normalizedName" }
            $unixMode = ($entry.ExternalAttributes -shr 16) -band 0xF000
            if ($unixMode -eq 0xA000) { throw "License archive contains a symbolic link: $normalizedName" }
            if (-not $entryName.EndsWith('/')) {
                $zipExpandedBytes += [long]$entry.Length
                if ($zipExpandedBytes -gt 2GB) { throw 'Expanded License archive exceeds 2 GB.' }
            }
        }
        if (-not $zipNames.Contains('License/backup-manifest.json')) { throw 'License archive manifest entry is missing.' }
    } finally { $zip.Dispose() }
    $payloadRoot = Join-Path $work 'Extracted'
    Expand-Archive -LiteralPath $zipPath -DestinationPath $payloadRoot
    $payload = Join-Path $payloadRoot 'License'
    $manifestPath = Join-Path $payload 'backup-manifest.json'
    if (!(Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw 'License backup manifest is missing.' }

    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    if ($manifest.format -ne 'DTIT-LICENSE-SERVER-BACKUP' -or [int]$manifest.version -ne 1) { throw 'Unsupported License backup manifest.' }
    $required = @('dtit-licenses.db','signing-private.key','signing-public.der.b64','license-server.crt','license-server-tls.key')
    $paths = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    [long]$totalBytes = 0
    foreach ($entry in @($manifest.files)) {
        $relative = [string]$entry.path
        if ([string]::IsNullOrWhiteSpace($relative) -or [IO.Path]::IsPathRooted($relative) -or $relative.Contains('/') -or $relative.Contains('\') -or $relative.Contains(':') -or $relative -notmatch '^[A-Za-z0-9._-]+$') {
            throw 'Unsafe License backup manifest path.'
        }
        if (-not $paths.Add($relative)) { throw "Duplicate License backup manifest path: $relative" }
        if ([string]$entry.sha256 -notmatch '^[A-Fa-f0-9]{64}$' -or [long]$entry.length -lt 0) { throw "Invalid manifest metadata: $relative" }
        $file = Join-Path $payload $relative
        if (!(Test-Path -LiteralPath $file -PathType Leaf)) { throw "Backup file missing: $relative" }
        $actualLength = (Get-Item -LiteralPath $file).Length
        $actualHash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
        if ($actualLength -ne [long]$entry.length -or $actualHash -ne [string]$entry.sha256) { throw "Backup integrity failed: $relative" }
        $totalBytes += $actualLength
        if ($totalBytes -gt 2GB) { throw 'Expanded License backup exceeds 2 GB.' }
    }
    foreach ($name in $required) {
        if (-not $paths.Contains($name)) { throw "Required License Server file absent from manifest: $name" }
    }
    $actualFiles = @(Get-ChildItem -LiteralPath $payload -File | Where-Object { $_.Name -ne 'backup-manifest.json' })
    if ($actualFiles.Count -ne $paths.Count) { throw 'Backup contains unmanifested or missing files.' }

    $verifier = Join-Path (Split-Path -Parent $PSScriptRoot) 'license-key-verify.exe'
    if (!(Test-Path -LiteralPath $verifier -PathType Leaf)) { throw 'License key verifier missing; cryptographic key-pair verification unavailable.' }
    & $verifier -private (Join-Path $payload 'signing-private.key') -public (Join-Path $payload 'signing-public.der.b64')
    if ($LASTEXITCODE -ne 0) { throw 'Backup signing key pair verification failed.' }

    [pscustomobject]@{
        integrity_verified = $true
        format = [string]$manifest.format
        version = [int]$manifest.version
        created_utc = [string]$manifest.created_utc
        file_count = $paths.Count
        expanded_bytes = $totalBytes
        license_database_present = $paths.Contains('dtit-licenses.db')
        signing_identity_verified = $true
        tls_certificate_present = $paths.Contains('license-server.crt')
        tls_private_key_present = $paths.Contains('license-server-tls.key')
        archive_sha256 = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    } | ConvertTo-Json -Compress -Depth 4
}
finally {
    if ($aes) { $aes.Dispose() }
    if ($hmac) { $hmac.Dispose() }
    if ($derived) { [Array]::Clear($derived,0,$derived.Length) }
    if ($plain) { [Array]::Clear($plain,0,$plain.Length) }
    $password = $null
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
