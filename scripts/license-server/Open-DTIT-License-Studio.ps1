$ErrorActionPreference = 'Stop'
$ownerDir = Join-Path $PSScriptRoot 'owner'
$ui = Join-Path $ownerDir 'Owner-License-Generator-UI.ps1'
$generator = Join-Path $ownerDir 'DTIT-Owner-License-Generator.exe'
if (-not (Test-Path -LiteralPath $ui)) { throw "License Studio UI is missing: $ui" }
if (-not (Test-Path -LiteralPath $generator)) { throw "License Studio engine is missing: $generator" }
$powerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
Start-Process -FilePath $powerShell -ArgumentList @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',('"' + $ui + '"')) -WorkingDirectory $ownerDir
