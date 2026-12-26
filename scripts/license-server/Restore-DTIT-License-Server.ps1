param([Parameter(Mandatory=$true)][string]$BackupPath,[switch]$ConfirmRestore)
$ErrorActionPreference='Stop'
if(-not $ConfirmRestore){throw 'Restore is destructive to an uninitialized License data root. Re-run with -ConfirmRestore only on a fresh License Server installation.'}
$root=Join-Path $env:ProgramData 'DTIT\License'
$scriptRoot=Split-Path -Parent $MyInvocation.MyCommand.Path
$start=Join-Path $scriptRoot 'Start-DTIT-License-Server.ps1'
$protect=Join-Path $scriptRoot 'Protect-DTIT-License-Key.ps1'
$verifier=Join-Path (Split-Path -Parent $PSScriptRoot) 'license-key-verify.exe'
if(!(Test-Path -LiteralPath $start) -or !(Test-Path -LiteralPath $protect) -or !(Test-Path -LiteralPath $verifier)){throw 'License Server recovery utilities are missing.'}
$installRoot=Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$expectedExe=Join-Path $installRoot 'license-server.exe'
$running=@(Get-CimInstance Win32_Process -ErrorAction Stop|Where-Object {[string]::Equals([string]$_.ExecutablePath,[string]$expectedExe,[StringComparison]::OrdinalIgnoreCase)})
if($running.Count -gt 0){throw 'Restore blocked: License Server process is running. Stop it before recovery.'}
if(Test-Path -LiteralPath $root){
 $existing=@(Get-ChildItem -LiteralPath $root -Force|Where-Object {$_.Name -ne 'Logs'})
 if($existing.Count -gt 0){throw 'Restore blocked: License data root contains existing files. No key, certificate, database or identity will be overwritten.'}
}else{New-Item -ItemType Directory -Force -Path $root|Out-Null}
$archive=(Resolve-Path -LiteralPath $BackupPath).Path
if((Get-Item -LiteralPath $archive).Length -gt 3GB){throw 'Encrypted License backup exceeds the 3 GB safety limit.'}
$all=[IO.File]::ReadAllBytes($archive)
if($all.Length -lt 88 -or [Text.Encoding]::ASCII.GetString($all,0,8) -ne 'DTITLSB1'){throw 'Unsupported or truncated License backup.'}
$bodyLen=$all.Length-32;$body=New-Object byte[] $bodyLen;[Array]::Copy($all,$body,$bodyLen)
$tag=New-Object byte[] 32;[Array]::Copy($all,$bodyLen,$tag,0,32)
$salt=New-Object byte[] 16;[Array]::Copy($all,8,$salt,0,16)
$iv=New-Object byte[] 16;[Array]::Copy($all,24,$iv,0,16)
$cipher=New-Object byte[] ($bodyLen-40);[Array]::Copy($all,40,$cipher,0,$cipher.Length)
$pw=Read-Host 'Enter License Server backup passphrase' -AsSecureString
$b=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($pw);try{$password=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($b)}finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b)}
$derived=$null;$aes=$null;$hmac=$null;$plain=$null
$work=Join-Path $env:TEMP ('DTIT-License-Restore-'+[guid]::NewGuid().ToString('N'))
$installed=@()
try{
 $kdf=New-Object Security.Cryptography.Rfc2898DeriveBytes($password,$salt,250000);$derived=$kdf.GetBytes(64);$kdf.Dispose()
 $hmac=New-Object Security.Cryptography.HMACSHA256 (,$derived[32..63]);$expected=$hmac.ComputeHash($body)
 $diff=0;for($i=0;$i -lt 32;$i++){$diff=$diff -bor ($tag[$i] -bxor $expected[$i])}
 if($diff -ne 0){throw 'Backup authentication failed: wrong passphrase or modified archive.'}
 $aes=[Security.Cryptography.Aes]::Create();$aes.KeySize=256;$aes.BlockSize=128;$aes.Mode='CBC';$aes.Padding='PKCS7';$aes.Key=$derived[0..31];$aes.IV=$iv
 $dec=$aes.CreateDecryptor();$plain=$dec.TransformFinalBlock($cipher,0,$cipher.Length);$dec.Dispose()
 New-Item -ItemType Directory -Force -Path $work|Out-Null
 $zipPath=Join-Path $work 'license.zip';[IO.File]::WriteAllBytes($zipPath,$plain)
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $zip=[IO.Compression.ZipFile]::OpenRead($zipPath)
 try{
  if($zip.Entries.Count -gt 100){throw 'License archive contains too many ZIP entries.'}
  $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($entry in $zip.Entries){
   $name=([string]$entry.FullName).Replace('\','/')
   if([string]::IsNullOrWhiteSpace($name) -or $name.StartsWith('/') -or $name.Contains(':') -or $name -match '(^|/)\.\.(/|$)' -or -not $name.StartsWith('License/',[StringComparison]::OrdinalIgnoreCase) -or -not $names.Add($name)){throw 'License archive contains unsafe or duplicate ZIP paths.'}
  }
 }finally{$zip.Dispose()}
 $extract=Join-Path $work 'Extracted';Expand-Archive -LiteralPath $zipPath -DestinationPath $extract
 $payload=Join-Path $extract 'License';$manifestPath=Join-Path $payload 'backup-manifest.json'
 if(!(Test-Path -LiteralPath $manifestPath)){throw 'License backup manifest missing.'}
 $m=Get-Content -LiteralPath $manifestPath -Raw|ConvertFrom-Json
 if($m.format -ne 'DTIT-LICENSE-SERVER-BACKUP' -or $m.version -ne 1){throw 'Unsupported License backup manifest.'}
 $required=@('dtit-licenses.db','signing-private.key','signing-public.der.b64','license-server.crt','license-server-tls.key')
 $paths=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
 [long]$total=0
  foreach($entry in $m.files){
   $relative=[string]$entry.path
   if([string]::IsNullOrWhiteSpace($relative) -or [IO.Path]::IsPathRooted($relative) -or $relative.Contains('/') -or $relative.Contains('\') -or $relative.Contains(':') -or $relative -notmatch '^[A-Za-z0-9._-]+$'){throw 'Unsafe License manifest path.'}
   if(-not $paths.Add($relative)){throw "Duplicate License manifest path: $relative"}
   if([string]$entry.sha256 -notmatch '^[A-Fa-f0-9]{64}$' -or [long]$entry.length -lt 0){throw "Invalid manifest metadata: $relative"}
   $file=Join-Path $payload $relative
   if(!(Test-Path -LiteralPath $file -PathType Leaf)){throw "Backup file missing: $relative"}
   if((Get-Item -LiteralPath $file).Length -ne [long]$entry.length -or (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $entry.sha256){throw "Backup integrity failed: $relative"}
   $total += [long]$entry.length;if($total -gt 2GB){throw 'Expanded License backup exceeds 2 GB.'}
  }
 foreach($name in $required){if(-not $paths.Contains($name)){throw "Required License file missing: $name"}}
 $actual=@(Get-ChildItem -LiteralPath $payload -File|Where-Object {$_.Name -ne 'backup-manifest.json'})
 if($actual.Count -ne $paths.Count){throw 'License archive contains unmanifested or missing files.'}
 & $verifier -private (Join-Path $payload 'signing-private.key') -public (Join-Path $payload 'signing-public.der.b64')
 if($LASTEXITCODE -ne 0){throw 'Ed25519 signing key pair verification failed.'}
 $cert=[Security.Cryptography.X509Certificates.X509Certificate2]::new((Join-Path $payload 'license-server.crt'))
 if($cert.NotAfter -le (Get-Date)){throw 'License TLS certificate is expired; restore aborted.'}
 $stage=Join-Path $work 'Stage';New-Item -ItemType Directory -Path $stage|Out-Null
 foreach($name in $paths){Copy-Item -LiteralPath (Join-Path $payload $name) -Destination (Join-Path $stage $name)}
 & $protect -KeyPath (Join-Path $stage 'signing-private.key')
 & $protect -KeyPath (Join-Path $stage 'license-server-tls.key')
 foreach($name in $paths){
  $destination=Join-Path $root $name
  if(Test-Path -LiteralPath $destination){throw "Restore refused to overwrite existing file: $name"}
  [IO.File]::Move((Join-Path $stage $name),$destination);$installed+= $destination
 }
 & $start
 $health=& curl.exe --silent --show-error --max-time 5 --cacert (Join-Path $root 'license-server.crt') 'https://127.0.0.1:8788/health' 2>$null
 if($LASTEXITCODE -ne 0 -or $health -notmatch '"status"\s*:\s*"ok"'){throw 'Restored License Server failed HTTPS health check; recovery rollback will remove only the newly restored files.'}
 Write-Host 'License Server restore succeeded. Signing identity, database and TLS health verified.' -ForegroundColor Green
 Write-Host "Restored files: $($installed.Count). Existing data was not overwritten."
}catch{
 $safeToRollback=$true
 if($installed.Count -gt 0){try{& (Join-Path $scriptRoot 'Stop-DTIT-License-Server.ps1')}catch{$safeToRollback=$false}}
 if($safeToRollback){foreach($file in $installed){if(Test-Path -LiteralPath $file){Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue}}}
 else{throw ('Restore failed and the License Server could not be confirmed stopped. Newly restored files were left in place for manual recovery; do not delete them while the service may be running. Cause: '+$_.Exception.Message)}
 throw
}finally{
 if($aes){$aes.Dispose()};if($hmac){$hmac.Dispose()}
 if($derived){[Array]::Clear($derived,0,$derived.Length)};if($plain){[Array]::Clear($plain,0,$plain.Length)}
 $password=$null
 if(Test-Path $work){Remove-Item $work -Recurse -Force}
}
 -or -not $paths.Add($relative)){throw 'Unsafe or duplicate License manifest path.'}
  if([string]$entry.sha256 -notmatch '^[A-Fa-f0-9]{64}$' -or [long]$entry.length -lt 0){throw "Invalid manifest metadata: $relative"}
  $file=Join-Path $payload $relative
  if(!(Test-Path -LiteralPath $file -PathType Leaf)){throw "Backup file missing: $relative"}
  if((Get-Item -LiteralPath $file).Length -ne [long]$entry.length -or (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $entry.sha256){throw "Backup integrity failed: $relative"}
  $total += [long]$entry.length;if($total -gt 2GB){throw 'Expanded License backup exceeds 2 GB.'}
 }
 foreach($name in $required){if(-not $paths.Contains($name)){throw "Required License file missing: $name"}}
 $actual=@(Get-ChildItem -LiteralPath $payload -File|Where-Object {$_.Name -ne 'backup-manifest.json'})
 if($actual.Count -ne $paths.Count){throw 'License archive contains unmanifested or missing files.'}
 & $verifier -private (Join-Path $payload 'signing-private.key') -public (Join-Path $payload 'signing-public.der.b64')
 if($LASTEXITCODE -ne 0){throw 'Ed25519 signing key pair verification failed.'}
 $cert=[Security.Cryptography.X509Certificates.X509Certificate2]::new((Join-Path $payload 'license-server.crt'))
 if($cert.NotAfter -le (Get-Date)){throw 'License TLS certificate is expired; restore aborted.'}
 $stage=Join-Path $work 'Stage';New-Item -ItemType Directory -Path $stage|Out-Null
 foreach($name in $paths){Copy-Item -LiteralPath (Join-Path $payload $name) -Destination (Join-Path $stage $name)}
 & $protect -KeyPath (Join-Path $stage 'signing-private.key')
 & $protect -KeyPath (Join-Path $stage 'license-server-tls.key')
 foreach($name in $paths){
  $destination=Join-Path $root $name
  if(Test-Path -LiteralPath $destination){throw "Restore refused to overwrite existing file: $name"}
  [IO.File]::Move((Join-Path $stage $name),$destination);$installed+= $destination
 }
 & $start
 $health=& curl.exe --silent --show-error --max-time 5 --cacert (Join-Path $root 'license-server.crt') 'https://127.0.0.1:8788/health' 2>$null
 if($LASTEXITCODE -ne 0 -or $health -notmatch '"status"\s*:\s*"ok"'){throw 'Restored License Server failed HTTPS health check; recovery rollback will remove only the newly restored files.'}
 Write-Host 'License Server restore succeeded. Signing identity, database and TLS health verified.' -ForegroundColor Green
 Write-Host "Restored files: $($installed.Count). Existing data was not overwritten."
}catch{
 try{& (Join-Path $scriptRoot 'Stop-DTIT-License-Server.ps1')}catch{}
 foreach($file in $installed){if(Test-Path -LiteralPath $file){Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue}}
 throw
}finally{
 if($aes){$aes.Dispose()};if($hmac){$hmac.Dispose()}
 if($derived){[Array]::Clear($derived,0,$derived.Length)};if($plain){[Array]::Clear($plain,0,$plain.Length)}
 $password=$null
 if(Test-Path $work){Remove-Item $work -Recurse -Force}
}
