param([Parameter(Mandatory=$true)][string]$BackupPath)
$ErrorActionPreference='Stop'
$archive=(Resolve-Path -LiteralPath $BackupPath).Path
if((Get-Item -LiteralPath $archive).Length -gt 3GB){throw 'Encrypted License backup exceeds the 3 GB safety limit.'}
$all=[IO.File]::ReadAllBytes($archive)
if($all.Length -lt 88 -or [Text.Encoding]::ASCII.GetString($all,0,8) -ne 'DTITLSB1'){throw 'Unsupported or truncated DTIT License backup.'}
$bodyLen=$all.Length-32;$body=New-Object byte[] $bodyLen;[Array]::Copy($all,$body,$bodyLen)
$tag=New-Object byte[] 32;[Array]::Copy($all,$bodyLen,$tag,0,32)
$salt=New-Object byte[] 16;[Array]::Copy($all,8,$salt,0,16)
$iv=New-Object byte[] 16;[Array]::Copy($all,24,$iv,0,16)
$cipher=New-Object byte[] ($bodyLen-40);[Array]::Copy($all,40,$cipher,0,$cipher.Length)
$pw=Read-Host 'Enter License Server backup passphrase' -AsSecureString
$b=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($pw);try{$password=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($b)}finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b)}
$derived=$null;$aes=$null;$hmac=$null;$plain=$null
$work=Join-Path $env:TEMP ('DTIT-License-Backup-Verify-'+[guid]::NewGuid().ToString('N'))
try{
 $kdf=New-Object Security.Cryptography.Rfc2898DeriveBytes($password,$salt,250000);$derived=$kdf.GetBytes(64);$kdf.Dispose()
 $hmac=New-Object Security.Cryptography.HMACSHA256 (,$derived[32..63]);$expected=$hmac.ComputeHash($body)
 $diff=0;for($i=0;$i -lt 32;$i++){$diff=$diff -bor ($tag[$i] -bxor $expected[$i])}
 if($diff -ne 0){throw 'Backup authentication failed: wrong passphrase or modified archive.'}
 $aes=[Security.Cryptography.Aes]::Create();$aes.KeySize=256;$aes.BlockSize=128;$aes.Mode='CBC';$aes.Padding='PKCS7';$aes.Key=$derived[0..31];$aes.IV=$iv
 $dec=$aes.CreateDecryptor();$plain=$dec.TransformFinalBlock($cipher,0,$cipher.Length);$dec.Dispose()
 New-Item -ItemType Directory -Force -Path $work|Out-Null
 $zip=Join-Path $work 'license.zip';[IO.File]::WriteAllBytes($zip,$plain)
 Expand-Archive -LiteralPath $zip -DestinationPath $work
 $payload=Join-Path $work 'License';$manifestPath=Join-Path $payload 'backup-manifest.json'
 if(!(Test-Path -LiteralPath $manifestPath)){throw 'License backup manifest is missing.'}
 $m=Get-Content -LiteralPath $manifestPath -Raw|ConvertFrom-Json
 if($m.format -ne 'DTIT-LICENSE-SERVER-BACKUP' -or $m.version -ne 1){throw 'Unsupported License backup manifest.'}
 $required=@('dtit-licenses.db','signing-private.key','signing-public.der.b64','license-server.crt','license-server-tls.key')
 $paths=[System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
 [long]$total=0
 foreach($entry in $m.files){
  $relative=[string]$entry.path
  if([IO.Path]::IsPathRooted($relative) -or $relative.Contains('/') -or $relative.Contains('\') -or $relative.Contains(':') -or $relative -notmatch '^[A-Za-z0-9._-]+{throw 'Unsafe or duplicate License backup manifest path.'}
  if([string]$entry.sha256 -notmatch '^[A-Fa-f0-9]{64}$' -or [long]$entry.length -lt 0){throw "Invalid manifest metadata: $relative"}
  $file=Join-Path $payload $relative
  if(!(Test-Path -LiteralPath $file -PathType Leaf)){throw "Backup file missing: $relative"}
  if((Get-Item -LiteralPath $file).Length -ne [long]$entry.length -or (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $entry.sha256){throw "Backup integrity failed: $relative"}
  $total += [long]$entry.length
  if($total -gt 2GB){throw 'Expanded License backup exceeds 2 GB.'}
 }
 foreach($name in $required){if(-not $paths.Contains($name)){throw "Required License Server file absent from manifest: $name"}}
 $actual=@(Get-ChildItem -LiteralPath $payload -File | Where-Object {$_.Name -ne 'backup-manifest.json'})
 if($actual.Count -ne $paths.Count){throw 'Backup contains unmanifested or missing files.'}
 $verifier=Join-Path (Split-Path -Parent $PSScriptRoot) 'license-key-verify.exe'
 if(!(Test-Path -LiteralPath $verifier)){throw 'License key verifier missing; cryptographic key-pair verification unavailable.'}
 & $verifier -private (Join-Path $payload 'signing-private.key') -public (Join-Path $payload 'signing-public.der.b64')
 if($LASTEXITCODE -ne 0){throw 'Backup signing key pair verification failed.'}
 [pscustomobject]@{
  integrity_verified=$true
  format=$m.format
  version=$m.version
  created_utc=$m.created_utc
  file_count=$paths.Count
  expanded_bytes=$total
  license_database_present=$paths.Contains('dtit-licenses.db')
  signing_identity_verified=$true
  tls_certificate_present=$paths.Contains('license-server.crt')
  tls_private_key_present=$paths.Contains('license-server-tls.key')
  archive_sha256=(Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
 }|ConvertTo-Json -Compress -Depth 4
}finally{
 if($aes){$aes.Dispose()};if($hmac){$hmac.Dispose()}
 if($derived){[Array]::Clear($derived,0,$derived.Length)};if($plain){[Array]::Clear($plain,0,$plain.Length)}
 $password=$null
 if(Test-Path $work){Remove-Item $work -Recurse -Force}
}
 -or -not $paths.Add($relative)){throw 'Unsafe or duplicate License backup manifest path.'}
  if([string]$entry.sha256 -notmatch '^[A-Fa-f0-9]{64}$' -or [long]$entry.length -lt 0){throw "Invalid manifest metadata: $relative"}
  $file=Join-Path $payload $relative
  if(!(Test-Path -LiteralPath $file -PathType Leaf)){throw "Backup file missing: $relative"}
  if((Get-Item -LiteralPath $file).Length -ne [long]$entry.length -or (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $entry.sha256){throw "Backup integrity failed: $relative"}
  $total += [long]$entry.length
  if($total -gt 2GB){throw 'Expanded License backup exceeds 2 GB.'}
 }
 foreach($name in $required){if(-not $paths.Contains($name)){throw "Required License Server file absent from manifest: $name"}}
 $actual=@(Get-ChildItem -LiteralPath $payload -File | Where-Object {$_.Name -ne 'backup-manifest.json'})
 if($actual.Count -ne $paths.Count){throw 'Backup contains unmanifested or missing files.'}
 $verifier=Join-Path (Split-Path -Parent $PSScriptRoot) 'license-key-verify.exe'
 if(!(Test-Path -LiteralPath $verifier)){throw 'License key verifier missing; cryptographic key-pair verification unavailable.'}
 & $verifier -private (Join-Path $payload 'signing-private.key') -public (Join-Path $payload 'signing-public.der.b64')
 if($LASTEXITCODE -ne 0){throw 'Backup signing key pair verification failed.'}
 [pscustomobject]@{
  integrity_verified=$true
  format=$m.format
  version=$m.version
  created_utc=$m.created_utc
  file_count=$paths.Count
  expanded_bytes=$total
  license_database_present=$paths.Contains('dtit-licenses.db')
  signing_identity_verified=$true
  tls_certificate_present=$paths.Contains('license-server.crt')
  tls_private_key_present=$paths.Contains('license-server-tls.key')
  archive_sha256=(Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
 }|ConvertTo-Json -Compress -Depth 4
}finally{
 if($aes){$aes.Dispose()};if($hmac){$hmac.Dispose()}
 if($derived){[Array]::Clear($derived,0,$derived.Length)};if($plain){[Array]::Clear($plain,0,$plain.Length)}
 $password=$null
 if(Test-Path $work){Remove-Item $work -Recurse -Force}
}
