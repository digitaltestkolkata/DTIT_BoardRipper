$ErrorActionPreference = 'Stop'
$installRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$issuer = Join-Path $installRoot 'license-issue.exe'
$verifier = Join-Path $installRoot 'license-key-verify.exe'
$privateKey = Join-Path $env:ProgramData 'DTIT\License\signing-private.key'
$publicConfig = Join-Path $installRoot 'licensing-public-config.json'
if (-not (Test-Path -LiteralPath $issuer)) { throw "License issuer is missing: $issuer. Install the latest DTIT Central Server build." }
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  Start-Process powershell.exe -Verb RunAs -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$PSCommandPath`"")
  exit
}
# Fail closed: Server private key must derive the Client's embedded public key.
if (-not (Test-Path -LiteralPath $verifier)) { throw 'SECURITY BLOCK: key verification utility is missing. Issuance disabled.' }
if (-not (Test-Path -LiteralPath $privateKey)) { throw 'SECURITY BLOCK: server signing private key is missing. Initialize the License Server first.' }
if (-not (Test-Path -LiteralPath $publicConfig)) { throw 'SECURITY BLOCK: embedded Client public-key configuration is missing. Rebuild with DTIT_LICENSE_PUBLIC_KEY.' }
$config = Get-Content -LiteralPath $publicConfig -Raw | ConvertFrom-Json
if ([string]::IsNullOrWhiteSpace([string]$config.publicKey)) { throw 'SECURITY BLOCK: embedded Client public key is empty.' }
$tempPublic = Join-Path ([IO.Path]::GetTempPath()) ('dtit-client-public-' + [guid]::NewGuid().ToString('N') + '.b64')
try {
  [IO.File]::WriteAllText($tempPublic, [string]$config.publicKey, [Text.Encoding]::ASCII)
  Write-Host 'Verifying Server signing key against the Client embedded public key...' -ForegroundColor Cyan
  & $verifier -private $privateKey -public $tempPublic
  if ($LASTEXITCODE -ne 0) { throw "SECURITY BLOCK: Ed25519 key verification failed (exit $LASTEXITCODE). Do not issue activation licenses." }
} finally { Remove-Item -LiteralPath $tempPublic -Force -ErrorAction SilentlyContinue }
Write-Host ''
Write-Host 'DTIT Activation License Provisioning' -ForegroundColor Cyan
Write-Host 'The activation key is displayed once. Save it securely and provide it only to the intended client.'
Write-Host ''
$plan = (Read-Host 'Plan (standard / professional / enterprise)').Trim().ToLowerInvariant()
if ($plan -notin @('standard','professional','enterprise')) { throw 'Invalid plan.' }
$daysText = Read-Host 'Validity in days (0 = perpetual; default 365)'
if ([string]::IsNullOrWhiteSpace($daysText)) { $daysText = '365' }
$days = 0
if (-not [int]::TryParse($daysText,[ref]$days) -or $days -lt 0 -or $days -gt 3650) { throw 'Validity must be 0 through 3650 days.' }
$deviceText = Read-Host 'Maximum devices (default 1)'
if ([string]::IsNullOrWhiteSpace($deviceText)) { $deviceText = '1' }
$devices = 0
if (-not [int]::TryParse($deviceText,[ref]$devices) -or $devices -lt 1 -or $devices -gt 100) { throw 'Maximum devices must be 1 through 100.' }
$fingerprint = (Read-Host 'Optional 64-character installation fingerprint (leave blank for first-activation binding)').Trim()
$args = @('-plan',$plan,'-days',[string]$days,'-devices',[string]$devices)
if ($fingerprint) { $args += @('-bind-fingerprint',$fingerprint) }
Write-Host ''
& $issuer @args
if ($LASTEXITCODE -ne 0) { throw "License issuance failed with exit code $LASTEXITCODE." }
Write-Host ''
Write-Host 'Record the key now. It cannot be recovered from the database; issue a replacement if lost.' -ForegroundColor Yellow
[void](Read-Host 'Press Enter to close')
