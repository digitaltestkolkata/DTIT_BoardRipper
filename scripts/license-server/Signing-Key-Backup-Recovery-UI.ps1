$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$me=[Security.Principal.WindowsIdentity]::GetCurrent();$principal=New-Object Security.Principal.WindowsPrincipal($me)
if(-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
  $argsLine='-NoProfile -STA -ExecutionPolicy Bypass -File "'+$PSCommandPath+'"'
  Start-Process powershell.exe -Verb RunAs -ArgumentList $argsLine
  exit
}
$form=New-Object Windows.Forms.Form;$form.Text='DTIT Signing Key Backup & Recovery';$form.Size=New-Object Drawing.Size(690,610);$form.StartPosition='CenterScreen';$form.BackColor=[Drawing.Color]::FromArgb(11,18,32);$form.ForeColor=[Drawing.Color]::White
$title=New-Object Windows.Forms.Label;$title.Text='SIGNING KEY BACKUP & RECOVERY';$title.Font=New-Object Drawing.Font('Segoe UI',17,[Drawing.FontStyle]::Bold);$title.Location=New-Object Drawing.Point(24,22);$title.Size=New-Object Drawing.Size(620,38);$form.Controls.Add($title)
$info=New-Object Windows.Forms.Label;$info.Text='Encrypted portable backup • integrity verification • fingerprint check • no-overwrite restore';$info.Location=New-Object Drawing.Point(26,70);$info.Size=New-Object Drawing.Size(625,42);$info.ForeColor=[Drawing.Color]::LightSteelBlue;$form.Controls.Add($info)
$warning=New-Object Windows.Forms.Label;$warning.Text='IMPORTANT: Store the backup file and its passphrase separately, off this Server PC. Restore never overwrites an existing signing key.';$warning.Location=New-Object Drawing.Point(26,126);$warning.Size=New-Object Drawing.Size(625,52);$warning.ForeColor=[Drawing.Color]::FromArgb(252,165,165);$form.Controls.Add($warning)
function New-ActionButton($text,$x,$y){$b=New-Object Windows.Forms.Button;$b.Text=$text;$b.Location=New-Object Drawing.Point($x,$y);$b.Size=New-Object Drawing.Size(285,58);$b.BackColor=[Drawing.Color]::FromArgb(25,45,70);$b.ForeColor=[Drawing.Color]::White;$b.FlatStyle='Flat';$b.Font=New-Object Drawing.Font('Segoe UI',10,[Drawing.FontStyle]::Bold);$form.Controls.Add($b);return $b}
$backup=New-ActionButton 'Create Encrypted Key Backup' 26 205
$restore=New-ActionButton 'Restore & Verify Key Backup' 337 205
$fullBackup=New-ActionButton 'Create Encrypted Full License Backup' 26 282
$verifyBackup=New-ActionButton 'Verify Full License Backup' 337 282
$fullBackup.Add_Click({
  $d=New-Object Windows.Forms.SaveFileDialog;$d.Title='Save encrypted DTIT License Server backup';$d.Filter='DTIT License Server backup (*.dtitlicensebackup)|*.dtitlicensebackup';$d.FileName='DTIT-License-Server-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.dtitlicensebackup'
  if($d.ShowDialog() -eq 'OK'){ $scriptPath=Join-Path $PSScriptRoot 'Backup-DTIT-License-Server.ps1';$arg='-NoProfile -NoExit -ExecutionPolicy Bypass -File "'+$scriptPath+'" -DestinationPath "'+$d.FileName+'"';Start-Process powershell.exe -Verb RunAs -ArgumentList $arg }
})
$verifyBackup.Add_Click({
  $d=New-Object Windows.Forms.OpenFileDialog;$d.Title='Verify encrypted DTIT License Server backup';$d.Filter='DTIT License Server backup (*.dtitlicensebackup)|*.dtitlicensebackup'
  if($d.ShowDialog() -eq 'OK'){ $scriptPath=Join-Path $PSScriptRoot 'Test-DTIT-License-Server-Backup.ps1';$arg='-NoProfile -NoExit -ExecutionPolicy Bypass -File "'+$scriptPath+'" -BackupPath "'+$d.FileName+'"';Start-Process powershell.exe -Verb RunAs -ArgumentList $arg }
})
$restoreFull=New-ActionButton 'Restore Full Backup (Fresh Server Only)' 26 359
$restoreFull.Add_Click({
  $d=New-Object Windows.Forms.OpenFileDialog;$d.Title='Select verified encrypted DTIT License Server backup';$d.Filter='DTIT License Server backup (*.dtitlicensebackup)|*.dtitlicensebackup'
  if($d.ShowDialog() -eq 'OK'){
    $answer=[Windows.Forms.MessageBox]::Show('This restore is permitted only on a fresh License Server installation whose License data root contains no existing database, signing key or TLS identity. Existing data is never overwritten. The server will be started and HTTPS health-checked. Continue?','Confirm Fresh License Server Restore','YesNo','Warning')
    if($answer -eq 'Yes'){ $scriptPath=Join-Path $PSScriptRoot 'Restore-DTIT-License-Server.ps1';$arg='-NoProfile -NoExit -ExecutionPolicy Bypass -File "'+$scriptPath+'" -BackupPath "'+$d.FileName+'" -ConfirmRestore';Start-Process powershell.exe -Verb RunAs -ArgumentList $arg }
  }
})
$note=New-Object Windows.Forms.Label;$note.Text='Full backup includes the license database, signing identity and TLS certificate/private key. It is encrypted with AES-256-CBC + HMAC-SHA256 and PBKDF2. Full restore is fresh-server only and refuses to overwrite existing identity or data. Central and License backups are separate operator steps.';$note.Location=New-Object Drawing.Point(26,440);$note.Size=New-Object Drawing.Size(625,85);$note.ForeColor=[Drawing.Color]::LightGray;$form.Controls.Add($note)
$backup.Add_Click({
  $d=New-Object Windows.Forms.SaveFileDialog;$d.Title='Save encrypted DTIT signing-key backup';$d.Filter='DTIT encrypted key backup (*.dtitkeybackup)|*.dtitkeybackup';$d.FileName='DTIT-Signing-Key-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.dtitkeybackup'
  if($d.ShowDialog() -eq 'OK'){ $scriptPath=Join-Path $PSScriptRoot 'Backup-DTIT-Signing-Key.ps1';$arg='-NoProfile -NoExit -ExecutionPolicy Bypass -File "'+$scriptPath+'" -DestinationPath "'+$d.FileName+'"';Start-Process powershell.exe -ArgumentList $arg }
})
$restore.Add_Click({
  $d=New-Object Windows.Forms.OpenFileDialog;$d.Title='Select encrypted DTIT signing-key backup';$d.Filter='DTIT encrypted key backup (*.dtitkeybackup)|*.dtitkeybackup'
  if($d.ShowDialog() -eq 'OK'){ $scriptPath=Join-Path $PSScriptRoot 'Restore-DTIT-Signing-Key.ps1';$arg='-NoProfile -NoExit -ExecutionPolicy Bypass -File "'+$scriptPath+'" -BackupPath "'+$d.FileName+'"';Start-Process powershell.exe -ArgumentList $arg }
})
[void]$form.ShowDialog()
