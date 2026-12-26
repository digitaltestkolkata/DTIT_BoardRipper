$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
$ownerDir = Join-Path $PSScriptRoot 'owner'
$ui = Join-Path $ownerDir 'Owner-License-Generator-UI.ps1'
$generator = Join-Path $ownerDir 'DTIT-Owner-License-Generator.exe'
$powerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

try {
  if (-not (Test-Path -LiteralPath $powerShell)) { throw "Windows PowerShell was not found: $powerShell" }
  if (-not (Test-Path -LiteralPath $ui)) { throw "License Studio UI is missing: $ui" }
  if (-not (Test-Path -LiteralPath $generator)) { throw "License Studio engine is missing: $generator" }
  $childArgs = @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',('"' + $ui + '"'))
  $child = Start-Process -FilePath $powerShell -ArgumentList $childArgs -WorkingDirectory $ownerDir -WindowStyle Normal -PassThru
  if (-not $child) { throw 'Windows did not create the License Studio process.' }
  Write-Host "DTIT License Studio launched (PID $($child.Id))."
} catch {
  [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'DTIT License Studio — Launch Failed','OK','Error') | Out-Null
  throw
}
