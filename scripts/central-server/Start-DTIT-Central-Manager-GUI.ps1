$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  $arguments = '-NoProfile -STA -ExecutionPolicy Bypass -File "' + $PSCommandPath + '"'
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $arguments
  exit 0
}

$InstallRoot = Split-Path -Parent $PSScriptRoot
$CentralScripts = Join-Path $InstallRoot 'scripts'
$LicenseScripts = Join-Path $InstallRoot 'license'
$DataRoot = Join-Path $env:ProgramData 'DTIT\Central'
$LicenseRoot = Join-Path $env:ProgramData 'DTIT\License'
$PowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'

$script:Form = New-Object System.Windows.Forms.Form
$script:Form.Text = 'DTIT Central Server Manager'
$script:Form.StartPosition = 'CenterScreen'
$script:Form.Size = New-Object System.Drawing.Size(1040,760)
$script:Form.MinimumSize = New-Object System.Drawing.Size(900,650)
$script:Form.BackColor = [System.Drawing.Color]::FromArgb(10,16,28)
$script:Form.ForeColor = [System.Drawing.Color]::FromArgb(226,232,240)
$script:Form.Font = New-Object System.Drawing.Font('Segoe UI',9)

$root = New-Object System.Windows.Forms.TableLayoutPanel
$root.Dock = 'Fill'
$root.Padding = New-Object System.Windows.Forms.Padding(20)
$root.ColumnCount = 1
$root.RowCount = 4
$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,82)))
$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,118)))
$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Percent,100)))
$root.RowStyles.Add((New-Object System.Windows.Forms.RowStyle([System.Windows.Forms.SizeType]::Absolute,42)))
$script:Form.Controls.Add($root)

$header = New-Object System.Windows.Forms.Panel
$header.Dock = 'Fill'
$title = New-Object System.Windows.Forms.Label
$title.Text = 'DTIT CENTRAL SERVER'
$title.Font = New-Object System.Drawing.Font('Segoe UI',19,[System.Drawing.FontStyle]::Bold)
$title.ForeColor = [System.Drawing.Color]::FromArgb(248,250,252)
$title.Location = New-Object System.Drawing.Point(0,2)
$title.Size = New-Object System.Drawing.Size(600,36)
$subtitle = New-Object System.Windows.Forms.Label
$subtitle.Text = 'LAN administration - security - certificates - backup and recovery'
$subtitle.ForeColor = [System.Drawing.Color]::FromArgb(148,163,184)
$subtitle.Location = New-Object System.Drawing.Point(2,44)
$subtitle.Size = New-Object System.Drawing.Size(700,24)
$header.Controls.AddRange(@($title,$subtitle))
$root.Controls.Add($header,0,0)

$cards = New-Object System.Windows.Forms.TableLayoutPanel
$cards.Dock = 'Fill'
$cards.ColumnCount = 3
$cards.RowCount = 1
1..3 | ForEach-Object { $cards.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent,33.33))) }
$root.Controls.Add($cards,0,1)

function New-StatusCard([string]$Caption) {
  $p = New-Object System.Windows.Forms.Panel
  $p.Dock = 'Fill'
  $p.Margin = New-Object System.Windows.Forms.Padding(0,0,10,0)
  $p.BackColor = [System.Drawing.Color]::FromArgb(20,31,49)
  $a = New-Object System.Windows.Forms.Label
  $a.Text = $Caption.ToUpperInvariant()
  $a.ForeColor = [System.Drawing.Color]::FromArgb(148,163,184)
  $a.Location = New-Object System.Drawing.Point(14,12)
  $a.Size = New-Object System.Drawing.Size(280,22)
  $b = New-Object System.Windows.Forms.Label
  $b.Text = 'Checking...'
  $b.Font = New-Object System.Drawing.Font('Segoe UI',17,[System.Drawing.FontStyle]::Bold)
  $b.ForeColor = [System.Drawing.Color]::FromArgb(251,191,36)
  $b.Location = New-Object System.Drawing.Point(14,40)
  $b.Size = New-Object System.Drawing.Size(280,34)
  $p.Controls.AddRange(@($a,$b))
  return @{ Panel=$p; Value=$b }
}
$centralCard = New-StatusCard 'Central API • TCP 8787'
$licenseCard = New-StatusCard 'License API • TCP 8788'
$hostCard = New-StatusCard 'Server computer'
$cards.Controls.Add($centralCard.Panel,0,0)
$cards.Controls.Add($licenseCard.Panel,1,0)
$cards.Controls.Add($hostCard.Panel,2,0)
$hostCard.Value.Text = $env:COMPUTERNAME
$hostCard.Value.Font = New-Object System.Drawing.Font('Segoe UI',14,[System.Drawing.FontStyle]::Bold)
$hostCard.Value.ForeColor = [System.Drawing.Color]::FromArgb(96,165,250)

$body = New-Object System.Windows.Forms.TableLayoutPanel
$body.Dock = 'Fill'
$body.ColumnCount = 2
$body.RowCount = 1
$body.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent,58)))
$body.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle([System.Windows.Forms.SizeType]::Percent,42)))
$root.Controls.Add($body,0,2)

$left = New-Object System.Windows.Forms.FlowLayoutPanel
$left.Dock = 'Fill'
$left.AutoScroll = $true
$left.WrapContents = $true
$left.Padding = New-Object System.Windows.Forms.Padding(0,0,10,0)
$body.Controls.Add($left,0,0)

$right = New-Object System.Windows.Forms.Panel
$right.Dock = 'Fill'
$right.BackColor = [System.Drawing.Color]::FromArgb(15,23,42)
$right.Padding = New-Object System.Windows.Forms.Padding(14)
$body.Controls.Add($right,1,0)
$logTitle = New-Object System.Windows.Forms.Label
$logTitle.Text = 'OPERATION LOG'
$logTitle.Font = New-Object System.Drawing.Font('Segoe UI',10,[System.Drawing.FontStyle]::Bold)
$logTitle.ForeColor = [System.Drawing.Color]::FromArgb(96,165,250)
$logTitle.Dock = 'Top'
$logTitle.Height = 28
$script:Log = New-Object System.Windows.Forms.TextBox
$script:Log.Multiline = $true
$script:Log.ReadOnly = $true
$script:Log.ScrollBars = 'Vertical'
$script:Log.WordWrap = $true
$script:Log.Dock = 'Fill'
$script:Log.BackColor = [System.Drawing.Color]::FromArgb(8,13,23)
$script:Log.ForeColor = [System.Drawing.Color]::FromArgb(203,213,225)
$script:Log.Font = New-Object System.Drawing.Font('Consolas',9)
$right.Controls.Add($script:Log)
$right.Controls.Add($logTitle)

$footer = New-Object System.Windows.Forms.Panel
$footer.Dock = 'Fill'
$script:Status = New-Object System.Windows.Forms.Label
$script:Status.Text = 'Ready • Controls run on this Windows Server PC.'
$script:Status.ForeColor = [System.Drawing.Color]::FromArgb(148,163,184)
$script:Status.Dock = 'Fill'
$script:Status.TextAlign = 'MiddleLeft'
$footer.Controls.Add($script:Status)
$root.Controls.Add($footer,0,3)

function Write-Log([string]$Message) {
  $script:Log.AppendText(('[' + (Get-Date -Format 'HH:mm:ss') + '] ' + $Message + [Environment]::NewLine))
}
function Get-ScriptPath([string]$Area,[string]$Name) {
  $base = if ($Area -eq 'license') { $LicenseScripts } else { $CentralScripts }
  $path = Join-Path $base $Name
  if (-not (Test-Path -LiteralPath $path)) { throw "Required manager component is missing: $path" }
  return $path
}
function Invoke-ManagerScript([string]$Area,[string]$Name,[switch]$Dialog) {
  try {
    $path = Get-ScriptPath $Area $Name
    $script:Status.Text = "Running $Name ..."
    $script:Form.UseWaitCursor = $true
    $script:Form.Refresh()
    if ($Dialog) {
      # Always launch dialogs in an independent visible PowerShell process.
      # The Manager UI stays alive while the child dialog is running.
      $childArgs = @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',('"' + $path + '"'))
      $child = Start-Process -FilePath $PowerShell -ArgumentList $childArgs -WorkingDirectory $InstallRoot -WindowStyle Normal -PassThru
      if (-not $child -or $child.HasExited) { throw "Could not keep the $Name dialog process running." }
      Write-Log "Launched $Name in separate process (PID $($child.Id)). Manager remains open."
    } else {
      $psi = New-Object System.Diagnostics.ProcessStartInfo
      $psi.FileName = $PowerShell
      $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $path + '"'
      $psi.UseShellExecute = $false
      $psi.CreateNoWindow = $true
      $psi.RedirectStandardOutput = $true
      $psi.RedirectStandardError = $true
      $proc = New-Object System.Diagnostics.Process
      $proc.StartInfo = $psi
      [void]$proc.Start()
      $stdout = $proc.StandardOutput.ReadToEnd()
      $stderr = $proc.StandardError.ReadToEnd()
      $proc.WaitForExit()
      if ($stdout) { Write-Log $stdout.TrimEnd() }
      if ($proc.ExitCode -ne 0) { throw ($stderr.Trim() + ' ' + $stdout.Trim()) }
      if ($stderr) { Write-Log $stderr.TrimEnd() }
      Write-Log "$Name completed successfully."
    }
    $script:Status.Text = "Completed: $Name"
  } catch {
    Write-Log ("ERROR: " + $_.Exception.Message)
    $script:Status.Text = "Failed: $Name"
    [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'DTIT Central Server Manager','OK','Error') | Out-Null
  } finally {
    $script:Form.UseWaitCursor = $false
    Update-ServerStatus
  }
}
function Add-ManagerButton([string]$Text,[string]$Area,[string]$ScriptName,[switch]$Dialog,[string]$Hint) {
  $button = New-Object System.Windows.Forms.Button
  $button.Text = $Text
  $button.Width = 230
  $button.Height = 62
  $button.Margin = New-Object System.Windows.Forms.Padding(0,0,10,10)
  $button.FlatStyle = 'Flat'
  $button.FlatAppearance.BorderColor = [System.Drawing.Color]::FromArgb(51,65,85)
  $button.BackColor = [System.Drawing.Color]::FromArgb(25,39,60)
  $button.ForeColor = [System.Drawing.Color]::FromArgb(226,232,240)
  $button.TextAlign = 'MiddleLeft'
  $button.Padding = New-Object System.Windows.Forms.Padding(12,0,4,0)
  $button.Font = New-Object System.Drawing.Font('Segoe UI',9,[System.Drawing.FontStyle]::Bold)
  $button.Add_Click({ Invoke-ManagerScript $Area $ScriptName -Dialog:$Dialog }.GetNewClosure())
  $left.Controls.Add($button)
}
function Test-LocalPort([int]$Port) {
  $client = New-Object System.Net.Sockets.TcpClient
  try {
    $task = $client.BeginConnect('127.0.0.1',$Port,$null,$null)
    if (-not $task.AsyncWaitHandle.WaitOne(800)) { return $false }
    $client.EndConnect($task)
    return $true
  } catch { return $false } finally { $client.Close() }
}
function Update-ServerStatus {
  $central = Test-LocalPort 8787
  $license = Test-LocalPort 8788
  $centralCard.Value.Text = if ($central) { 'LISTENING' } else { 'STOPPED / OFFLINE' }
  $centralCard.Value.ForeColor = if ($central) { [System.Drawing.Color]::FromArgb(74,222,128) } else { [System.Drawing.Color]::FromArgb(248,113,113) }
  $licenseCard.Value.Text = if ($license) { 'LISTENING' } else { 'STOPPED / OFFLINE' }
  $licenseCard.Value.ForeColor = if ($license) { [System.Drawing.Color]::FromArgb(74,222,128) } else { [System.Drawing.Color]::FromArgb(248,113,113) }
}
Add-ManagerButton 'Start Central Server' 'central' 'Start-DTIT-Central-Server.ps1'
Add-ManagerButton 'Stop Central Server' 'central' 'Stop-DTIT-Central-Server.ps1'
Add-ManagerButton 'Start License Server' 'license' 'Start-DTIT-License-Server.ps1'
Add-ManagerButton 'Stop License Server' 'license' 'Stop-DTIT-License-Server.ps1'
Add-ManagerButton 'Initialize License Server' 'license' 'Initialize-DTIT-License-Server-UI.ps1' -Dialog
Add-ManagerButton 'Create Activation License' 'license' 'Issue-DTIT-Activation-License-UI.ps1' -Dialog
Add-ManagerButton 'Open License Studio (Online / Offline)' 'license' 'Open-DTIT-License-Studio.ps1' -Dialog
Add-ManagerButton 'Signing Key Backup & Recovery' 'license' 'Signing-Key-Backup-Recovery-UI.ps1' -Dialog
Add-ManagerButton 'Network Diagnostics' 'central' 'Get-DTIT-Central-Network.ps1'
Add-ManagerButton 'Export Central TLS Certificate' 'central' 'Export-DTIT-Central-Certificate-UI.ps1' -Dialog
Add-ManagerButton 'Trust Client Central Certificate' 'central' 'Install-DTIT-Central-Certificate-UI.ps1' -Dialog
Add-ManagerButton 'Export License TLS Certificate' 'license' 'Export-DTIT-License-Certificate-UI.ps1' -Dialog
Add-ManagerButton 'Trust Client License Certificate' 'license' 'Install-DTIT-License-Certificate-UI.ps1' -Dialog
Add-ManagerButton 'Create Server Backup' 'central' 'Backup-DTIT-Central-UI.ps1' -Dialog
Add-ManagerButton 'Restore Server Backup' 'central' 'Restore-DTIT-Central-UI.ps1' -Dialog
Add-ManagerButton 'Recover Super Admin Password' 'central' 'Reset-DTIT-Super-Admin-Password.ps1' -Dialog

$refresh = New-Object System.Windows.Forms.Button
$refresh.Text = 'Refresh status'
$refresh.Width = 150
$refresh.Height = 30
$refresh.Anchor = 'Top,Right'
$refresh.Location = New-Object System.Drawing.Point(850,16)
$refresh.Add_Click({ Update-ServerStatus; Write-Log 'Server status refreshed.' })
$header.Controls.Add($refresh)

$openWeb = New-Object System.Windows.Forms.Button
$openWeb.Text = 'Open Web Administration'
$openWeb.Width = 210
$openWeb.Height = 30
$openWeb.Location = New-Object System.Drawing.Point(630,16)
$openWeb.Add_Click({
  try { Start-Process 'https://localhost:8787' ; Write-Log 'Opened web administration. Complete first-run setup using the server-local bootstrap token if required.' }
  catch { [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'Open Web Administration','OK','Error') | Out-Null }
})
$header.Controls.Add($openWeb)

$script:Timer = New-Object System.Windows.Forms.Timer
$script:Timer.Interval = 5000
$script:Timer.Add_Tick({ Update-ServerStatus })
$script:Timer.Start()
$script:Form.Add_Shown({ Update-ServerStatus; Write-Log 'Manager ready. Server data remains under ProgramData; this window does not expose database files or private keys.' })
$script:Form.Add_FormClosed({ $script:Timer.Stop(); $script:Timer.Dispose() })
[void]$script:Form.ShowDialog()
