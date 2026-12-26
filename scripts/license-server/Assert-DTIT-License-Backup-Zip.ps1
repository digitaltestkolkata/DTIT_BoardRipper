[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$ZipPath)
$ErrorActionPreference = 'Stop'
$resolved = (Resolve-Path -LiteralPath $ZipPath).Path
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [IO.Compression.ZipFile]::OpenRead($resolved)
try {
    if ($zip.Entries.Count -gt 100) { throw 'License archive contains too many ZIP entries.' }
    $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    [long]$expanded = 0
    foreach ($entry in $zip.Entries) {
        $raw = [string]$entry.FullName
        $normalized = $raw.Replace('\','/')
        if ([string]::IsNullOrWhiteSpace($raw) -or $normalized.StartsWith('/') -or $normalized.Contains(':') -or $normalized -match '(^|/)\.\.(/|$)' -or $raw.Contains('\') -or -not $normalized.StartsWith('License/',[StringComparison]::OrdinalIgnoreCase)) {
            throw 'License archive contains an unsafe ZIP entry path.'
        }
        if (-not $names.Add($normalized)) { throw "License archive contains a duplicate ZIP entry: $normalized" }
        $unixMode = ($entry.ExternalAttributes -shr 16) -band 0xF000
        if ($unixMode -eq 0xA000) { throw "License archive contains a symbolic link: $normalized" }
        if (-not $raw.EndsWith('/')) {
            $expanded += [long]$entry.Length
            if ($expanded -gt 2GB) { throw 'Expanded License archive exceeds 2 GB.' }
        }
    }
    if (-not $names.Contains('License/backup-manifest.json')) { throw 'License archive manifest entry is missing.' }
    [pscustomobject]@{valid=$true;entry_count=$zip.Entries.Count;expanded_bytes=$expanded}
} finally { $zip.Dispose() }