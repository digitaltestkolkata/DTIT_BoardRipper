$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  $arguments = '-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -WindowStyle Hidden -ArgumentList $arguments
  exit 0
}
$open = New-Object System.Windows.Forms.OpenFileDialog
$open.Title = 'Select a verified DTIT Central backup archive'
$open.Filter = 'DTIT Central backup (*.zip)|*.zip'
$open.Multiselect = $false
if ($open.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { exit 0 }
$previewScript = Join-Path $PSScriptRoot 'Test-DTIT-Central-Backup.ps1'
$previewRaw = & $previewScript -BackupPath $open.FileName
$preview = ($previewRaw -join [Environment]::NewLine) | ConvertFrom-Json
if (-not $preview.manifest_valid) { throw 'Backup preview did not confirm manifest integrity.' }
$sizeGB = [Math]::Round(([double]$preview.total_bytes / 1GB),2)
$warning = @(
  'RESTORE WILL REPLACE THE CURRENT CENTRAL DATA DIRECTORY.'
  ''
  'Backup integrity: VERIFIED (SHA-256 manifest and file lengths)'
  ('Created UTC: ' + $preview.created_utc)
  ('Files: ' + $preview.file_count + ' · Size: ' + $sizeGB + ' GB')
  ('Database files: ' + $preview.database_file_count + ' · Central auth DB: ' + $preview.central_auth_database_present + ' · Vault files: ' + $preview.vault_file_count)
  ('Central TLS certificate: ' + $preview.central_tls_certificate_present)
  ('Central TLS private key: ' + $preview.central_tls_private_key_present)
  ('Bootstrap token included: ' + $preview.bootstrap_secret_present)
  'License Server identity: NOT INCLUDED in this Central-only archive.'
  ''
  'The restore retains the previous Central data folder, restarts the server and checks HTTPS health. If startup fails, it attempts rollback.'
  ''
  'Continue with this backup?'
) -join [Environment]::NewLine
$answer = [System.Windows.Forms.MessageBox]::Show($warning,'Verified DTIT Central Restore Preview','YesNo','Warning')
if ($answer -ne [System.Windows.Forms.DialogResult]::Yes) { exit 0 }
try {
  $script = Join-Path $PSScriptRoot 'Restore-DTIT-Central.ps1'
  $output = @(& $script -BackupPath $open.FileName -ConfirmRestore *>&1 | ForEach-Object { $_.ToString() })
  [System.Windows.Forms.MessageBox]::Show('Restore completed and Central Server health was verified. The previous data folder has been retained for rollback.','DTIT Central Restore Complete','OK','Information') | Out-Null
} catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'DTIT Central Restore Failed','OK','Error') | Out-Null; exit 1 }