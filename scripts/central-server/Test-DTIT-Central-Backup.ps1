param(
    [Parameter(Mandatory=$true)][string]$BackupPath
)
$ErrorActionPreference = 'Stop'
$archive = (Resolve-Path -LiteralPath $BackupPath).Path
if ((Get-Item -LiteralPath $archive).Length -gt 20GB) { throw 'Backup archive exceeds the 20 GB safety limit.' }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$work = Join-Path $env:TEMP ('DTIT-Central-Backup-Preview-' + [guid]::NewGuid().ToString('N'))
try {
    $zip = [System.IO.Compression.ZipFile]::OpenRead($archive)
    try {
        if ($zip.Entries.Count -gt 500002) { throw 'Backup archive contains too many ZIP entries.' }
        $zipPaths = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        [long]$zipExpandedBytes = 0
        $manifestEntryFound = $false
        foreach ($entry in $zip.Entries) {
            $name = ([string]$entry.FullName).Replace('\','/')
            if ([string]::IsNullOrWhiteSpace($name) -or $name.StartsWith('/') -or $name -match '(^|/)\.\.(/|$)' -or $name.Contains(':')) { throw 'Backup ZIP contains an unsafe entry path.' }
            if (-not $name.StartsWith('Central/',[StringComparison]::OrdinalIgnoreCase)) { throw 'Backup ZIP contains an entry outside the Central data root.' }
            if (-not $zipPaths.Add($name)) { throw "Backup ZIP contains a duplicate entry: $name" }
            if ($name -eq 'Central/backup-manifest.json') { $manifestEntryFound = $true }
            if (-not $name.EndsWith('/')) {
                $zipExpandedBytes += [long]$entry.Length
                if ($zipExpandedBytes -gt 100GB) { throw 'Backup ZIP expanded size exceeds the 100 GB safety limit.' }
            }
        }
        if (-not $manifestEntryFound) { throw 'Backup manifest is missing.' }
    } finally { $zip.Dispose() }

    New-Item -ItemType Directory -Force -Path $work | Out-Null
    Expand-Archive -LiteralPath $archive -DestinationPath $work
    $payload = Join-Path $work 'Central'
    $manifestPath = Join-Path $payload 'backup-manifest.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    if ($manifest.format -ne 'DTIT-CENTRAL-BACKUP' -or $manifest.version -ne 1) { throw 'Unsupported backup format.' }
    $entries = @($manifest.files)
    if ($entries.Count -gt 500000) { throw 'Backup contains too many file entries.' }
    $expectedPaths = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    [long]$totalBytes = 0
    $databaseFiles = 0
    $centralAuthDatabase = $false
    $vaultFiles = 0
    $tlsCertificate = $false
    $tlsPrivateKey = $false
    $bootstrapSecret = $false
    foreach ($entry in $entries) {
        $relative = [string]$entry.path
        if ([string]::IsNullOrWhiteSpace($relative) -or [IO.Path]::IsPathRooted($relative) -or $relative -match '(^|/)\.\.(/|$)' -or $relative.Contains(':') -or $relative.Contains('\')) { throw 'Backup manifest contains an unsafe relative path.' }
        if (-not $expectedPaths.Add($relative)) { throw "Backup manifest contains a duplicate path: $relative" }
        if ([string]$entry.sha256 -notmatch '^[A-Fa-f0-9]{64}$' -or [long]$entry.length -lt 0) { throw "Backup manifest metadata is invalid: $relative" }
        $file = Join-Path $payload ($relative.Replace('/','\'))
        if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Backup file missing: $relative" }
        $actual = Get-FileHash -LiteralPath $file -Algorithm SHA256
        $length = (Get-Item -LiteralPath $file).Length
        if ($actual.Hash -ne $entry.sha256 -or $length -ne [long]$entry.length) { throw "Backup integrity check failed: $relative" }
        $totalBytes += $length
        if ($totalBytes -gt 100GB) { throw 'Expanded backup exceeds the 100 GB safety limit.' }
        if ($relative -match '\.(db|sqlite|sqlite3)$') { $databaseFiles++ }
        if ($relative -eq 'central-auth.db') { $centralAuthDatabase = $true }
        if ($relative -match '^Vault/') { $vaultFiles++ }
        if ($relative -eq 'central-server.crt') { $tlsCertificate = $true }
        if ($relative -eq 'central-server.key') { $tlsPrivateKey = $true }
        if ($relative -eq 'central-bootstrap.token') { $bootstrapSecret = $true }
    }
    $actualFiles = @(Get-ChildItem -LiteralPath $payload -File -Recurse | Where-Object { $_.FullName -ne $manifestPath })
    if ($actualFiles.Count -ne $expectedPaths.Count) { throw 'Backup contains missing or unmanifested files.' }
    if (-not $centralAuthDatabase) { throw 'Central auth database is missing from the backup; restore preview is blocked.' }
    $archiveHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    [pscustomobject]@{
        manifest_valid = $true
        format = [string]$manifest.format
        version = [int]$manifest.version
        created_utc = [string]$manifest.created_utc
        file_count = $entries.Count
        total_bytes = $totalBytes
        database_file_count = $databaseFiles
        central_auth_database_present = $centralAuthDatabase
        vault_file_count = $vaultFiles
        central_tls_certificate_present = $tlsCertificate
        central_tls_private_key_present = $tlsPrivateKey
        bootstrap_secret_present = $bootstrapSecret
        license_server_identity_included = $false
        archive_sha256 = $archiveHash
    } | ConvertTo-Json -Compress -Depth 4
} finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
) { $databaseFiles++ }
        if ($relative -eq 'central-auth.db') { $centralAuthDatabase = $true }
        if ($relative -match '^Vault/') { $vaultFiles++ }
        if ($relative -eq 'central-server.crt') { $tlsCertificate = $true }
        if ($relative -eq 'central-server.key') { $tlsPrivateKey = $true }
        if ($relative -eq 'central-bootstrap.token') { $bootstrapSecret = $true }
    }
    $actualFiles = @(Get-ChildItem -LiteralPath $payload -File -Recurse | Where-Object { $_.FullName -ne $manifestPath })
    if ($actualFiles.Count -ne $expectedPaths.Count) { throw 'Backup contains missing or unmanifested files.' }
    $archiveHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    [pscustomobject]@{
        manifest_valid = $true
        format = [string]$manifest.format
        version = [int]$manifest.version
        created_utc = [string]$manifest.created_utc
        file_count = $entries.Count
        total_bytes = $totalBytes
        database_file_count = $databaseFiles
        vault_file_count = $vaultFiles
        central_tls_certificate_present = $tlsCertificate
        central_tls_private_key_present = $tlsPrivateKey
        bootstrap_secret_present = $bootstrapSecret
        license_server_identity_included = $false
        archive_sha256 = $archiveHash
    } | ConvertTo-Json -Compress -Depth 4
} finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
) { $databaseFiles++ }
        if ($relative -eq 'central-auth.db') { $centralAuthDatabase = $true }
        if ($relative -match '^Vault/') { $vaultFiles++ }
        if ($relative -eq 'central-server.crt') { $tlsCertificate = $true }
        if ($relative -eq 'central-server.key') { $tlsPrivateKey = $true }
        if ($relative -eq 'central-bootstrap.token') { $bootstrapSecret = $true }
    }
    $actualFiles = @(Get-ChildItem -LiteralPath $payload -File -Recurse | Where-Object { $_.FullName -ne $manifestPath })
    if ($actualFiles.Count -ne $expectedPaths.Count) { throw 'Backup contains missing or unmanifested files.' }
    if (-not $centralAuthDatabase) { throw 'Central auth database is missing from the backup; restore preview is blocked.' }
    $archiveHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    [pscustomobject]@{
        manifest_valid = $true
        format = [string]$manifest.format
        version = [int]$manifest.version
        created_utc = [string]$manifest.created_utc
        file_count = $entries.Count
        total_bytes = $totalBytes
        database_file_count = $databaseFiles
        central_auth_database_present = $centralAuthDatabase
        vault_file_count = $vaultFiles
        central_tls_certificate_present = $tlsCertificate
        central_tls_private_key_present = $tlsPrivateKey
        bootstrap_secret_present = $bootstrapSecret
        license_server_identity_included = $false
        archive_sha256 = $archiveHash
    } | ConvertTo-Json -Compress -Depth 4
} finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
) { $databaseFiles++ }
        if ($relative -eq 'central-auth.db') { $centralAuthDatabase = $true }
        if ($relative -match '^Vault/') { $vaultFiles++ }
        if ($relative -eq 'central-server.crt') { $tlsCertificate = $true }
        if ($relative -eq 'central-server.key') { $tlsPrivateKey = $true }
        if ($relative -eq 'central-bootstrap.token') { $bootstrapSecret = $true }
    }
    $actualFiles = @(Get-ChildItem -LiteralPath $payload -File -Recurse | Where-Object { $_.FullName -ne $manifestPath })
    if ($actualFiles.Count -ne $expectedPaths.Count) { throw 'Backup contains missing or unmanifested files.' }
    $archiveHash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
    [pscustomobject]@{
        manifest_valid = $true
        format = [string]$manifest.format
        version = [int]$manifest.version
        created_utc = [string]$manifest.created_utc
        file_count = $entries.Count
        total_bytes = $totalBytes
        database_file_count = $databaseFiles
        vault_file_count = $vaultFiles
        central_tls_certificate_present = $tlsCertificate
        central_tls_private_key_present = $tlsPrivateKey
        bootstrap_secret_present = $bootstrapSecret
        license_server_identity_included = $false
        archive_sha256 = $archiveHash
    } | ConvertTo-Json -Compress -Depth 4
} finally {
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
