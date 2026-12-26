param([Parameter(Mandatory=$true)][string]$DestinationPath)
$ErrorActionPreference='Stop'
$root=Join-Path $env:ProgramData 'DTIT\License'
$scriptRoot=Split-Path -Parent $MyInvocation.MyCommand.Path
$stop=Join-Path $scriptRoot 'Stop-DTIT-License-Server.ps1'
$start=Join-Path $scriptRoot 'Start-DTIT-License-Server.ps1'
$verifier=Join-Path (Split-Path -Parent $PSScriptRoot) 'license-key-verify.exe'
$required=@('dtit-licenses.db','signing-private.key','signing-public.der.b64','license-server.crt','license-server-tls.key')
if(!(Test-Path -LiteralPath $root -PathType Container)){throw 'License data root not found.'}
if(!(Test-Path -LiteralPath $stop) -or !(Test-Path -LiteralPath $start)){throw 'License Server stop/start scripts are missing.'}
if(!(Test-Path -LiteralPath $verifier)){throw 'License key-pair verifier is missing; backup cannot verify the production signing identity.'}
foreach($name in $required){if(!(Test-Path -LiteralPath (Join-Path $root $name) -PathType Leaf)){throw "Required License Server file missing: $name"}}
$dest=[IO.Path]::GetFullPath($DestinationPath)
if(Test-Path -LiteralPath $dest){throw 'Destination already exists. Backups are never overwritten.'}
if($dest.StartsWith(([IO.Path]::GetFullPath($root).TrimEnd('\')+'\'),[StringComparison]::OrdinalIgnoreCase)){throw 'Backup destination must be outside the live License data directory.'}
$parent=Split-Path -Parent $dest
if(!(Test-Path -LiteralPath $parent)){New-Item -ItemType Directory -Force -Path $parent|Out-Null}
$work=Join-Path $env:TEMP ('DTIT-License-Backup-'+[guid]::NewGuid().ToString('N'))
$verify=Join-Path $env:TEMP ('DTIT-License-Verify-'+[guid]::NewGuid().ToString('N'))
$wasHealthy=$false;$stopped=$false;$zipPath=Join-Path $work 'license-server.zip'
function Test-LicenseHealth {
 $cert=Join-Path $root 'license-server.crt'
 $health=& curl.exe --silent --show-error --max-time 3 --cacert $cert 'https://127.0.0.1:8788/health' 2>$null
 return ($LASTEXITCODE -eq 0 -and $health -match '"status"\s*:\s*"ok"')
}
function Get-Plain([Security.SecureString]$s){$b=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($s);try{[Runtime.InteropServices.Marshal]::PtrToStringBSTR($b)}finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b)}}
$pw1=$null;$pw2=$null;$p1=$null;$p2=$null;$derived=$null;$plain=$null;$aes=$null;$hmac=$null
try{
 $installRoot=Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
 $expectedExe=Join-Path $installRoot 'license-server.exe'
 $running=@(Get-CimInstance Win32_Process -ErrorAction Stop | Where-Object {[string]::Equals([string]$_.ExecutablePath,[string]$expectedExe,[StringComparison]::OrdinalIgnoreCase)})
 if($running.Count -gt 1){throw 'Multiple License Server processes are running. Stop duplicate instances before backup.'}
 $wasHealthy=Test-LicenseHealth
 if($running.Count -eq 1 -and -not $wasHealthy){throw 'License Server process is running but HTTPS health is not verified. Backup aborted to avoid copying a live SQLite database.'}
 if($wasHealthy){
  & $stop
  $confirmed=$false
  for($i=0;$i -lt 15;$i++){Start-Sleep -Seconds 1;if(-not (Test-LicenseHealth)){$confirmed=$true;break}}
  if(-not $confirmed){throw 'License Server did not stop cleanly. Database backup aborted.'}
  $stopped=$true
 }
 New-Item -ItemType Directory -Force -Path $work,$verify|Out-Null
 $payload=Join-Path $work 'License'
 New-Item -ItemType Directory -Force -Path $payload|Out-Null
 foreach($name in $required){Copy-Item -LiteralPath (Join-Path $root $name) -Destination (Join-Path $payload $name)}
 foreach($sidecar in @('dtit-licenses.db-wal','dtit-licenses.db-shm','dtit-licenses.db-journal')){ $sidecarPath=Join-Path $root $sidecar; if(Test-Path -LiteralPath $sidecarPath -PathType Leaf){Copy-Item -LiteralPath $sidecarPath -Destination (Join-Path $payload $sidecar)} }
 $pubTmp=Join-Path $work 'signing-public.der.b64'
 & $verifier -private (Join-Path $payload 'signing-private.key') -public (Join-Path $payload 'signing-public.der.b64')
 if($LASTEXITCODE -ne 0){throw 'Production Ed25519 signing key pair verification failed.'}
 $files=@(Get-ChildItem -LiteralPath $payload -File | ForEach-Object {[pscustomobject]@{path=$_.Name;sha256=(Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash;length=$_.Length}})
 $manifest=[pscustomobject]@{format='DTIT-LICENSE-SERVER-BACKUP';version=1;created_utc=[DateTime]::UtcNow.ToString('o');files=$files;license_database='dtit-licenses.db';signing_algorithm='Ed25519';tls_files=@('license-server.crt','license-server-tls.key')}
 $manifest|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $payload 'backup-manifest.json') -Encoding UTF8
 Compress-Archive -LiteralPath $payload -DestinationPath $zipPath -CompressionLevel Optimal
 if((Get-Item -LiteralPath $zipPath).Length -gt 2GB){throw 'License backup ZIP exceeds 2 GB safety limit.'}
 $pw1=Read-Host 'Create unique License Server backup passphrase (minimum 16 characters)' -AsSecureString
 $pw2=Read-Host 'Confirm backup passphrase' -AsSecureString
 $p1=Get-Plain $pw1;$p2=Get-Plain $pw2
 if($p1.Length -lt 16 -or $p1 -cne $p2){throw 'Passphrase confirmation failed or passphrase is shorter than 16 characters.'}
 $plain=[IO.File]::ReadAllBytes($zipPath)
 $salt=New-Object byte[] 16;$iv=New-Object byte[] 16
 $rng=[Security.Cryptography.RandomNumberGenerator]::Create();$rng.GetBytes($salt);$rng.GetBytes($iv);$rng.Dispose()
 $kdf=New-Object Security.Cryptography.Rfc2898DeriveBytes($p1,$salt,250000);$derived=$kdf.GetBytes(64);$kdf.Dispose()
 $aes=[Security.Cryptography.Aes]::Create();$aes.KeySize=256;$aes.BlockSize=128;$aes.Mode='CBC';$aes.Padding='PKCS7';$aes.Key=$derived[0..31];$aes.IV=$iv
 $enc=$aes.CreateEncryptor();$cipher=$enc.TransformFinalBlock($plain,0,$plain.Length);$enc.Dispose()
 $magic=[Text.Encoding]::ASCII.GetBytes('DTITLSB1')
 $body=New-Object byte[] (40+$cipher.Length)
 [Array]::Copy($magic,0,$body,0,8);[Array]::Copy($salt,0,$body,8,16);[Array]::Copy($iv,0,$body,24,16);[Array]::Copy($cipher,0,$body,40,$cipher.Length)
 $hmac=New-Object Security.Cryptography.HMACSHA256 (,$derived[32..63]);$tag=$hmac.ComputeHash($body)
 $all=New-Object byte[] ($body.Length+32);[Array]::Copy($body,$all,$body.Length);[Array]::Copy($tag,0,$all,$body.Length,32)
 $fs=[IO.File]::Open($dest,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None);try{$fs.Write($all,0,$all.Length);$fs.Flush($true)}finally{$fs.Dispose()}
 # Round-trip decrypt and validate HMAC + manifest file hashes before reporting success.
 $saved=[IO.File]::ReadAllBytes($dest);$savedBodyLen=$saved.Length-32
 if($savedBodyLen -lt 56){throw 'Encrypted backup round-trip failed: archive truncated.'}
 $savedBody=New-Object byte[] $savedBodyLen;[Array]::Copy($saved,0,$savedBody,0,$savedBodyLen)
 $savedTag=New-Object byte[] 32;[Array]::Copy($saved,$savedBodyLen,$savedTag,0,32)
 $checkMac=New-Object Security.Cryptography.HMACSHA256 (,$derived[32..63]);$expected=$checkMac.ComputeHash($savedBody)
 $diff=0;for($i=0;$i -lt 32;$i++){$diff=$diff -bor ($savedTag[$i] -bxor $expected[$i])};if($diff -ne 0){throw 'Encrypted backup round-trip HMAC check failed.'}
 $checkAes=[Security.Cryptography.Aes]::Create();$checkAes.KeySize=256;$checkAes.BlockSize=128;$checkAes.Mode='CBC';$checkAes.Padding='PKCS7';$checkAes.Key=$derived[0..31]
 $savedIV=New-Object byte[] 16;[Array]::Copy($saved,24,$savedIV,0,16);$checkAes.IV=$savedIV
 $savedCipher=New-Object byte[] ($savedBodyLen-40);[Array]::Copy($saved,40,$savedCipher,0,$savedCipher.Length)
 $dec=$checkAes.CreateDecryptor();$roundTrip=$dec.TransformFinalBlock($savedCipher,0,$savedCipher.Length);$dec.Dispose();$checkAes.Dispose()
 $roundZip=Join-Path $verify 'roundtrip.zip';[IO.File]::WriteAllBytes($roundZip,$roundTrip)
 $extract=Join-Path $verify 'Extracted';Expand-Archive -LiteralPath $roundZip -DestinationPath $extract
 $verified=Join-Path $extract 'License';$manifestPath=Join-Path $verified 'backup-manifest.json'
 $m=Get-Content -LiteralPath $manifestPath -Raw|ConvertFrom-Json
 if($m.format -ne 'DTIT-LICENSE-SERVER-BACKUP' -or $m.version -ne 1){throw 'Backup manifest format invalid.'}
 foreach($entry in $m.files){$f=Join-Path $verified ([string]$entry.path);if(!(Test-Path -LiteralPath $f -PathType Leaf)){throw "Round-trip file missing: $($entry.path)"};if((Get-Item $f).Length -ne [long]$entry.length -or (Get-FileHash $f -Algorithm SHA256).Hash -ne $entry.sha256){throw "Round-trip file integrity failed: $($entry.path)"}}
 & $verifier -private (Join-Path $verified 'signing-private.key') -public (Join-Path $verified 'signing-public.der.b64')
 if($LASTEXITCODE -ne 0){throw 'Round-trip signing identity verification failed.'}
 $acl=Get-Acl -LiteralPath $dest;$acl.SetAccessRuleProtection($true,$false)
 $me=[Security.Principal.WindowsIdentity]::GetCurrent().Name;$acl.SetOwner([Security.Principal.NTAccount]$me)
 $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($me,'FullControl','Allow')))
 $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule('BUILTIN\Administrators','FullControl','Allow')))
 Set-Acl -LiteralPath $dest -AclObject $acl
 Write-Host 'Encrypted License Server backup created and round-trip verified.' -ForegroundColor Green
 Write-Host "Archive: $dest"
 Write-Host "SHA-256: $((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash)"
 Write-Host "Files: $(@($m.files).Count) · DB: dtit-licenses.db · Signing key pair: verified · TLS certificate/key: included"
 Write-Host 'Store the archive and passphrase separately. Never upload or share unencrypted License Server key material.'
}finally{
 if($aes){$aes.Dispose()};if($hmac){$hmac.Dispose()}
 if($derived){[Array]::Clear($derived,0,$derived.Length)};if($plain){[Array]::Clear($plain,0,$plain.Length)}
 if($stopped -and $wasHealthy){& $start; if(-not (Test-LicenseHealth)){throw 'Backup created or failed, but License Server did not pass its post-backup health check.'}}
 if(Test-Path $work){Remove-Item $work -Recurse -Force};if(Test-Path $verify){Remove-Item $verify -Recurse -Force}
 $p1=$null;$p2=$null
}
