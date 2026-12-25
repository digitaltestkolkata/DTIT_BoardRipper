param([Parameter(Mandatory=$true)][string]$BackupPath)
$ErrorActionPreference='Stop'
$root=Join-Path $env:ProgramData 'DTIT\License'
$priv=Join-Path $root 'signing-private.key';$pub=Join-Path $root 'signing-public.der.b64'
$verifier=Join-Path (Split-Path -Parent $PSScriptRoot) 'license-key-verify.exe'
if((Test-Path $priv) -or (Test-Path $pub)){throw 'Restore blocked: signing key file already exists. It will NEVER be overwritten. Back up current files and use a reviewed recovery procedure.'}
if(!(Test-Path $verifier)){throw 'license-key-verify.exe missing. Restore cannot verify key pair.'}
$src=(Resolve-Path -LiteralPath $BackupPath).Path;$all=[IO.File]::ReadAllBytes($src)
if($all.Length -lt 88){throw 'Backup file is truncated or invalid.'}
$magic=[Text.Encoding]::ASCII.GetString($all,0,8);if($magic -ne 'DTITKEY1'){throw 'Unsupported signing backup format.'}
$bodyLen=$all.Length-32;$body=New-Object byte[] $bodyLen;[Array]::Copy($all,$body,$bodyLen);$tag=New-Object byte[] 32;[Array]::Copy($all,$bodyLen,$tag,0,32)
$salt=New-Object byte[] 16;[Array]::Copy($all,8,$salt,0,16);$iv=New-Object byte[] 16;[Array]::Copy($all,24,$iv,0,16)
$cipher=New-Object byte[] ($bodyLen-40);[Array]::Copy($all,40,$cipher,0,$cipher.Length)
$pw=Read-Host 'Enter signing backup passphrase' -AsSecureString
$b=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($pw);try{$password=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($b)}finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b)}
$derived=$null;$aes=$null;$hmac=$null;$plain=$null
$work=Join-Path $env:TEMP ('DTIT-Key-Restore-'+[guid]::NewGuid().ToString('N'));New-Item -ItemType Directory -Path $work|Out-Null
try{
  $kdf=New-Object Security.Cryptography.Rfc2898DeriveBytes($password,$salt,250000);$derived=$kdf.GetBytes(64);$kdf.Dispose()
  $hmac=New-Object Security.Cryptography.HMACSHA256 (,$derived[32..63]);$expected=$hmac.ComputeHash($body)
  $diff=0;for($i=0;$i -lt 32;$i++){$diff=$diff -bor ($tag[$i] -bxor $expected[$i])};if($diff -ne 0){throw 'Backup integrity/authentication check failed. Wrong passphrase or modified backup.'}
  $aes=[Security.Cryptography.Aes]::Create();$aes.KeySize=256;$aes.BlockSize=128;$aes.Mode='CBC';$aes.Padding='PKCS7';$aes.Key=$derived[0..31];$aes.IV=$iv
  $dec=$aes.CreateDecryptor();$plain=$dec.TransformFinalBlock($cipher,0,$cipher.Length);$dec.Dispose()
  $data=[Text.Encoding]::UTF8.GetString($plain)|ConvertFrom-Json
  if($data.format -ne 'DTIT-SIGNING-KEY-BACKUP' -or $data.version -ne 1 -or $data.algorithm -ne 'Ed25519'){throw 'Backup manifest is not a supported DTIT Ed25519 key backup.'}
  $tmpPriv=Join-Path $work 'signing-private.key';$tmpPub=Join-Path $work 'signing-public.der.b64'
  [IO.File]::WriteAllText($tmpPriv,[string]$data.privateKey,[Text.Encoding]::ASCII);[IO.File]::WriteAllText($tmpPub,([string]$data.publicKey).Trim(),[Text.Encoding]::ASCII)
  & $verifier -private $tmpPriv -public $tmpPub
  if($LASTEXITCODE -ne 0){throw 'Backup keypair fingerprint verification failed. Restore aborted.'}
  $finger=(Get-FileHash -LiteralPath $tmpPub -Algorithm SHA256).Hash
  Write-Host "Verified public-key file SHA-256: $finger" -ForegroundColor Green
  New-Item -ItemType Directory -Force -Path $root|Out-Null
  $stage=Join-Path $root ('restore-stage-'+[guid]::NewGuid().ToString('N'));New-Item -ItemType Directory -Path $stage|Out-Null
  Copy-Item $tmpPriv (Join-Path $stage 'signing-private.key');Copy-Item $tmpPub (Join-Path $stage 'signing-public.der.b64')
  $protect=Join-Path $PSScriptRoot 'Protect-DTIT-License-Key.ps1'
  & $protect -KeyPath (Join-Path $stage 'signing-private.key')
  try{
    if((Test-Path $priv) -or (Test-Path $pub)){throw 'Restore blocked: destination key appeared during restore; no overwrite performed.'}
    [IO.File]::Move((Join-Path $stage 'signing-private.key'),$priv)
    try{[IO.File]::Move((Join-Path $stage 'signing-public.der.b64'),$pub)}catch{Remove-Item $priv -Force -ErrorAction SilentlyContinue;throw}
  }finally{if(Test-Path $stage){Remove-Item $stage -Recurse -Force}}
  Write-Host 'Signing identity restored successfully. Existing Client builds using this public key remain compatible.' -ForegroundColor Green
} finally {if($aes){$aes.Dispose()};if($hmac){$hmac.Dispose()};if($derived){[Array]::Clear($derived,0,$derived.Length)};if($plain){[Array]::Clear($plain,0,$plain.Length)};$password=$null;if(Test-Path $work){Remove-Item $work -Recurse -Force}}
