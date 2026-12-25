$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  $argLine = '-NoProfile -STA -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
  Start-Process powershell.exe -Verb RunAs -ArgumentList $argLine
  exit
}
$installRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$issuer = Join-Path $installRoot 'license-issue.exe'
$verifier = Join-Path $installRoot 'license-key-verify.exe'
$privateKey = Join-Path $env:ProgramData 'DTIT\License\signing-private.key'
$publicConfig = Join-Path $installRoot 'licensing-public-config.json'
$form = New-Object System.Windows.Forms.Form
$form.Text = 'DTIT Activation License'
$form.StartPosition = 'CenterParent'
$form.Size = New-Object System.Drawing.Size(720,600)
$form.MinimumSize = New-Object System.Drawing.Size(680,540)
$form.BackColor = [Drawing.Color]::FromArgb(10,16,28)
$form.ForeColor = [Drawing.Color]::FromArgb(226,232,240)
$form.Font = New-Object Drawing.Font('Segoe UI',9)
function AddLabel($text,$x,$y,$w=190) {
  $l=New-Object Windows.Forms.Label
  $l.Text=$text; $l.Location=New-Object Drawing.Point($x,$y); $l.Size=New-Object Drawing.Size($w,24)
  $l.ForeColor=[Drawing.Color]::FromArgb(203,213,225); $form.Controls.Add($l); return $l
}
$title=AddLabel 'CREATE ACTIVATION LICENSE' 22 18 620
$title.Font=New-Object Drawing.Font('Segoe UI',17,[Drawing.FontStyle]::Bold)
$hint=AddLabel 'Server signing key is checked against the Client build before every issue operation.' 24 58 650
$hint.ForeColor=[Drawing.Color]::FromArgb(148,163,184)
[void](AddLabel 'License plan' 26 112)
$plan=New-Object Windows.Forms.ComboBox
$plan.Location=New-Object Drawing.Point(220,108); $plan.Size=New-Object Drawing.Size(220,28); $plan.DropDownStyle='DropDownList'
[void]$plan.Items.AddRange(@('standard','professional','enterprise')); $plan.SelectedIndex=0
[void](AddLabel 'Validity days (0 = perpetual)' 26 158)
$days=New-Object Windows.Forms.NumericUpDown
$days.Location=New-Object Drawing.Point(220,154); $days.Minimum=0; $days.Maximum=3650; $days.Value=365
[void](AddLabel 'Maximum devices' 26 204)
$devices=New-Object Windows.Forms.NumericUpDown
$devices.Location=New-Object Drawing.Point(220,200); $devices.Minimum=1; $devices.Maximum=100; $devices.Value=1
[void](AddLabel 'Optional install fingerprint' 26 250)
$fingerprint=New-Object Windows.Forms.TextBox
$fingerprint.Location=New-Object Drawing.Point(220,246); $fingerprint.Size=New-Object Drawing.Size(430,26)
$verify=New-Object Windows.Forms.Button
$verify.Text='Verify signing key'; $verify.Location=New-Object Drawing.Point(26,294); $verify.Size=New-Object Drawing.Size(180,38)
$issue=New-Object Windows.Forms.Button
$issue.Text='Create activation license'; $issue.Location=New-Object Drawing.Point(220,294); $issue.Size=New-Object Drawing.Size(210,38); $issue.Enabled=$false
$status=AddLabel 'Not verified. License creation is locked until verification succeeds.' 28 340 640
$status.ForeColor=[Drawing.Color]::FromArgb(251,191,36)
$output=New-Object Windows.Forms.TextBox
$output.Location=New-Object Drawing.Point(26,376); $output.Size=New-Object Drawing.Size(640,130); $output.Multiline=$true; $output.ReadOnly=$true; $output.ScrollBars='Vertical'; $output.BackColor=[Drawing.Color]::FromArgb(8,13,23); $output.ForeColor=[Drawing.Color]::FromArgb(203,213,225); $output.Font=New-Object Drawing.Font('Consolas',9)
$copy=New-Object Windows.Forms.Button
$copy.Text='Copy activation key'; $copy.Location=New-Object Drawing.Point(26,518); $copy.Size=New-Object Drawing.Size(170,32); $copy.Enabled=$false
$copy.Add_Click({
  $match=[regex]::Match($output.Text,'DTIT(?:-[A-Z2-7]{5}){4,6}')
  if($match.Success){[Windows.Forms.Clipboard]::SetText($match.Value);[Windows.Forms.MessageBox]::Show('Activation key copied. Store it securely.','DTIT')|Out-Null}
})
$close=New-Object Windows.Forms.Button
$close.Text='Close'; $close.Location=New-Object Drawing.Point(566,518); $close.Size=New-Object Drawing.Size(100,32); $close.Add_Click({$form.Close()})
$script:verified=$false
$verify.Add_Click({
  $issue.Enabled=$false; $copy.Enabled=$false; $script:verified=$false; $output.Clear()
  try {
    foreach($p in @($verifier,$privateKey,$publicConfig)){if(-not(Test-Path -LiteralPath $p)){throw "Missing required component: $p"}}
    $cfg=Get-Content -LiteralPath $publicConfig -Raw|ConvertFrom-Json
    if([string]::IsNullOrWhiteSpace([string]$cfg.publicKey)){throw 'Client public key is empty. Rebuild Client with Owner public key.'}
    $temp=Join-Path ([IO.Path]::GetTempPath()) ('dtit-public-'+[guid]::NewGuid().ToString('N')+'.b64')
    try {
      [IO.File]::WriteAllText($temp,[string]$cfg.publicKey,[Text.Encoding]::ASCII)
      $psi=New-Object Diagnostics.ProcessStartInfo
      $psi.FileName=$verifier; $psi.Arguments='-private "'+$privateKey+'" -public "'+$temp+'"'; $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true; $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
      $p=[Diagnostics.Process]::Start($psi); $stdout=$p.StandardOutput.ReadToEnd(); $stderr=$p.StandardError.ReadToEnd(); $p.WaitForExit()
      $output.Text=$stdout+$stderr
      if($p.ExitCode -ne 0 -or $stdout -notmatch 'RESULT: MATCHED'){throw 'Signing key mismatch. License creation remains locked.'}
    } finally {Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue}
    $script:verified=$true; $issue.Enabled=$true; $status.Text='VERIFIED: Server and Client Ed25519 keys match.'; $status.ForeColor=[Drawing.Color]::FromArgb(74,222,128)
  } catch {$status.Text='Verification failed: '+$_.Exception.Message; $status.ForeColor=[Drawing.Color]::FromArgb(248,113,113); $output.AppendText([Environment]::NewLine+$_.Exception.Message)}
})
$issue.Add_Click({
  if(-not $script:verified){[Windows.Forms.MessageBox]::Show('Verify signing key first.','Security check')|Out-Null;return}
  if(-not(Test-Path -LiteralPath $issuer)){[Windows.Forms.MessageBox]::Show('license-issue.exe is missing.','DTIT')|Out-Null;return}
  $fp=$fingerprint.Text.Trim()
  if($fp -and $fp -notmatch '^[0-9a-fA-F]{64}$'){[Windows.Forms.MessageBox]::Show('Fingerprint must be 64 hexadecimal characters.','Invalid fingerprint')|Out-Null;return}
  if([Windows.Forms.MessageBox]::Show('Create this activation license? The key is displayed once.','Confirm','YesNo','Question') -ne [Windows.Forms.DialogResult]::Yes){return}
  $issue.Enabled=$false; $verify.Enabled=$false; $form.UseWaitCursor=$true; $form.Refresh()
  try {
    $args=@('-plan',[string]$plan.SelectedItem,'-days',[string]$days.Value,'-devices',[string]$devices.Value)
    if($fp){$args+=@('-bind-fingerprint',$fp)}
    $quoted=$args|ForEach-Object{'"'+([string]$_).Replace('"','\"')+'"'}
    $psi=New-Object Diagnostics.ProcessStartInfo
    $psi.FileName=$issuer; $psi.Arguments=$quoted -join ' '; $psi.WorkingDirectory=$installRoot; $psi.UseShellExecute=$false; $psi.CreateNoWindow=$true; $psi.RedirectStandardOutput=$true; $psi.RedirectStandardError=$true
    $p=[Diagnostics.Process]::Start($psi); $stdout=$p.StandardOutput.ReadToEnd(); $stderr=$p.StandardError.ReadToEnd(); $p.WaitForExit()
    $output.Text=$stdout+$stderr
    if($p.ExitCode -ne 0){throw 'License issuance failed. Review output.'}
    $copy.Enabled=$true; $status.Text='License created. Copy and securely record the activation key now.'; $status.ForeColor=[Drawing.Color]::FromArgb(74,222,128)
  } catch {$status.Text=$_.Exception.Message; $status.ForeColor=[Drawing.Color]::FromArgb(248,113,113);$output.AppendText([Environment]::NewLine+$_.Exception.Message)}
  finally {$verify.Enabled=$true;$form.UseWaitCursor=$false}
})
$form.Controls.AddRange(@($plan,$days,$devices,$fingerprint,$verify,$issue,$output,$copy,$close))
[void]$form.ShowDialog()
