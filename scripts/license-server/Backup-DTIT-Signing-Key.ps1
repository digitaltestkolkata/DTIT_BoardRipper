param([Parameter(Mandatory=$true)][string]$DestinationPath)
$ErrorActionPreference='Stop'
$root=Join-Path $env:ProgramData 'DTIT\License'
$priv=Join-Path $root 'signing-private.key'
$pub=Join-Path $root 'signing-public.der.b64'
$verifier=Join-Path (Split-Path -Parent $PSScriptRoot) 'license-key-verify.exe'
if(!(Test-Path -LiteralPath $priv -PathType Leaf) -or !(Test-Path -LiteralPath $pub -PathType Leaf)){throw 'Both production signing key files must exist. Backup cancelled.'}
if(!(Test-Path -LiteralPath $verifier -PathType Leaf)){throw 'license-key-verify.exe missing. Cannot verify key pair.'}
$tmpPub=Join-Path $env:TEMP ('dtit-pub-'+[guid]::NewGuid().ToString('N')+'.b64')
try {
  Copy-Item -LiteralPath $pub -Destination $tmpPub
  & $verifier -private $priv -public $tmpPub
  if($LASTEXITCODE -ne 0){throw 'Signing key pair mismatch. Backup cancelled.'}
} finally {Remove-Item -LiteralPath $tmpPub -Force -ErrorAction SilentlyContinue}
$dest=[IO.Path]::GetFullPath($DestinationPath)
if(Test-Path -LiteralPath $dest){throw 'Destination already exists. Choose a new filename; existing backups are never overwritten.'}
$parent=Split-Path -Parent $dest
if(!(Test-Path -LiteralPath $parent)){New-Item -ItemType Directory -Force -Path $parent|Out-Null}
function Get-Plain([Security.SecureString]$s){$b=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($s);try{[Runtime.InteropServices.Marshal]::PtrToStringBSTR($b)}finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b)}}
$pw1=Read-Host 'Create backup password (use a unique strong passphrase)' -AsSecureString
$pw2=Read-Host 'Confirm backup password' -AsSecureString
$p1=Get-Plain $pw1;$p2=Get-Plain $pw2
if($p1.Length -lt 14 -or $p1 -cne $p2){throw 'Password confirmation failed or password is shorter than 14 characters.'}
$plain=$null;$derived=$null;$aes=$null;$hmac=$null
try{
  $salt=New-Object byte[] 16;$iv=New-Object byte[] 16
  $rng=[Security.Cryptography.RandomNumberGenerator]::Create();$rng.GetBytes($salt);$rng.GetBytes($iv);$rng.Dispose()
  $kdf=New-Object Security.Cryptography.Rfc2898DeriveBytes($p1,$salt,250000)
  $derived=$kdf.GetBytes(64);$kdf.Dispose()
  $payload=[ordered]@{format='DTIT-SIGNING-KEY-BACKUP';version=1;createdUtc=[DateTime]::UtcNow.ToString('o');algorithm='Ed25519';kdf='PBKDF2-SHA256-250000';encryption='AES-256-CBC-HMAC-SHA256';privateKey=[Convert]::ToBase64String([IO.File]::ReadAllBytes($priv));publicKey=([IO.File]::ReadAllText($pub)).Trim()}
  $plain=[Text.Encoding]::UTF8.GetBytes(($payload|ConvertTo-Json -Compress -Depth 4))
  $aes=[Security.Cryptography.Aes]::Create();$aes.KeySize=256;$aes.BlockSize=128;$aes.Mode='CBC';$aes.Padding='PKCS7';$aes.Key=$derived[0..31];$aes.IV=$iv
  $enc=$aes.CreateEncryptor();$cipher=$enc.TransformFinalBlock($plain,0,$plain.Length);$enc.Dispose()
  $magic=[Text.Encoding]::ASCII.GetBytes("DTITKEY1")
  $body=New-Object byte[] ($magic.Length+$salt.Length+$iv.Length+$cipher.Length)
  [Array]::Copy($magic,0,$body,0,8);[Array]::Copy($salt,0,$body,8,16);[Array]::Copy($iv,0,$body,24,16);[Array]::Copy($cipher,0,$body,40,$cipher.Length)
  $hmac=New-Object Security.Cryptography.HMACSHA256 (,$derived[32..63]);$tag=$hmac.ComputeHash($body)
  $all=New-Object byte[] ($body.Length+$tag.Length);[Array]::Copy($body,$all,$body.Length);[Array]::Copy($tag,0,$all,$body.Length,32)
  $fs=[IO.File]::Open($dest,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None);try{$fs.Write($all,0,$all.Length);$fs.Flush($true)}finally{$fs.Dispose()}
  $acl=Get-Acl -LiteralPath $dest;$acl.SetAccessRuleProtection($true,$false);$me=[Security.Principal.WindowsIdentity]::GetCurrent().Name;$acl.SetOwner([Security.Principal.NTAccount]$me);$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($me,'FullControl','Allow')));$acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule('BUILTIN\Administrators','FullControl','Allow')));Set-Acl -LiteralPath $dest -AclObject $acl
  Write-Host "Encrypted signing-key backup created: $dest" -ForegroundColor Green
  Write-Host "Backup SHA-256: $((Get-FileHash -LiteralPath $dest -Algorithm SHA256).Hash)"
  Write-Host 'Store this backup and passphrase separately from the Server PC. Never email or upload the private key unencrypted.'
} finally {if($aes){$aes.Dispose()};if($hmac){$hmac.Dispose()};if($derived){[Array]::Clear($derived,0,$derived.Length)};if($plain){[Array]::Clear($plain,0,$plain.Length)};$p1=$null;$p2=$null}
