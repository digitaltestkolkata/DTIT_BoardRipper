[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$DataRoot,
    [Parameter(Mandatory=$true)][string[]]$InstalledFiles,
    [Parameter(Mandatory=$true)][string]$StopScript
)
$ErrorActionPreference = 'Stop'
$root = [IO.Path]::GetFullPath($DataRoot).TrimEnd([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar)
if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw 'Rollback data root does not exist.' }
if (-not (Test-Path -LiteralPath $StopScript -PathType Leaf)) { throw 'License stop script is missing; rollback cannot prove the service is stopped.' }
$validated = [Collections.Generic.List[string]]::new()
foreach ($item in $InstalledFiles) {
    $full = [IO.Path]::GetFullPath($item)
    $prefix = $root + [IO.Path]::DirectorySeparatorChar
    if (-not $full.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)) { throw "Rollback refused a path outside the License data root: $full" }
    if (Test-Path -LiteralPath $full) { $validated.Add($full) }
}
# Never delete restored identity or database files until service stop has succeeded.
& $StopScript
if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) { throw 'License stop script returned a failure exit code; restored files were retained.' }
foreach ($file in $validated) {
    Remove-Item -LiteralPath $file -Force -ErrorAction Stop
}
[pscustomobject]@{ stopped = $true; removed_count = $validated.Count; retained_count = 0 }
