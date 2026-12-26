$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$ownerDir = Join-Path $PSScriptRoot 'owner'
$ui = Join-Path $ownerDir 'Owner-License-Generator-UI.ps1'
$generator = Join-Path $ownerDir 'DTIT-Owner-License-Generator.exe'

try {
  if (-not (Test-Path -LiteralPath $ui)) { throw "License Studio UI is missing: $ui" }
  if (-not (Test-Path -LiteralPath $generator)) { throw "License Studio engine is missing: $generator" }

  # IMPORTANT: Run the WinForms UI in THIS dedicated child PowerShell process.
  # Do not Start-Process a second PowerShell and immediately exit the wrapper.
  # ShowDialog() is modal and blocks here until the user closes License Studio,
  # so the Manager can track the actual UI process lifetime.
  Write-Host "Starting DTIT License Studio UI..."
  . $ui
  Write-Host "DTIT License Studio closed."
} catch {
  $message = $_.Exception.ToString()
  try {
    [System.Windows.Forms.MessageBox]::Show($message,'DTIT License Studio — Startup Failed','OK','Error') | Out-Null
  } catch {}
  [Console]::Error.WriteLine($message)
  exit 1
}
