$ErrorActionPreference = 'Stop'
$InstallRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$DataRoot = Join-Path $env:ProgramData 'DTIT\License'
$Keygen = Join-Path $InstallRoot 'license-keygen.exe'
$CertGen = Join-Path $InstallRoot 'license-certgen.exe'
$PrivateKey = Join-Path $DataRoot 'signing-private.key'
$PublicKey = Join-Path $DataRoot 'signing-public.der.b64'
$Cert = Join-Path $DataRoot 'license-server.crt'
$TlsKey = Join-Path $DataRoot 'license-server-tls.key'
$ServerName = [string]$env:COMPUTERNAME
if ([string]::IsNullOrWhiteSpace($ServerName)) { throw 'Windows computer name could not be detected.' }
New-Item -ItemType Directory -Force -Path $DataRoot | Out-Null
if (-not (Test-Path $Keygen) -or -not (Test-Path $CertGen)) { throw 'License provisioning utilities are missing. Reinstall the current DTIT Central Server package.' }
if (-not (Test-Path $PrivateKey) -and -not (Test-Path $PublicKey)) {
    & $Keygen -private $PrivateKey -public $PublicKey
    if ($LASTEXITCODE -ne 0) { throw 'Ed25519 key generation failed.' }
} elseif (-not (Test-Path $PrivateKey) -or -not (Test-Path $PublicKey)) {
    throw 'Only one Ed25519 key file exists. Stop and investigate; do not overwrite key material.'
}
if (-not (Test-Path $Cert) -and -not (Test-Path $TlsKey)) {
    # Include the current preferred LAN IPv4 as an IP SAN for users who need
    # the numeric address. The stable Windows hostname remains preferred.
    $LanIPv4 = Get-NetIPAddress -AddressFamily IPv4 -AddressState Preferred -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -notlike '127.*' -and $_.IPAddress -notlike '169.254.*' } |
        Select-Object -First 1 -ExpandProperty IPAddress
    if ($LanIPv4) {
        & $CertGen -dns $ServerName -ip $LanIPv4 -cert $Cert -key $TlsKey
    } else {
        & $CertGen -dns $ServerName -cert $Cert -key $TlsKey
    }
    if ($LASTEXITCODE -ne 0) { throw 'TLS certificate generation failed.' }
} elseif (-not (Test-Path $Cert) -or -not (Test-Path $TlsKey)) {
    throw 'Only one TLS file exists. Stop and investigate; do not overwrite TLS material.'
}
$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$protect = Join-Path $scriptDir 'Protect-DTIT-License-Key.ps1'
& $protect -KeyPath $PrivateKey
& $protect -KeyPath $TlsKey

# Diagnose the exact production trust relationship without exposing private material.
$Verifier = Join-Path $InstallRoot 'license-key-verify.exe'
$ClientConfig = Join-Path $InstallRoot 'licensing-public-config.json'
if ((Test-Path -LiteralPath $Verifier) -and (Test-Path -LiteralPath $ClientConfig)) {
    $ClientPublic = (Get-Content -LiteralPath $ClientConfig -Raw | ConvertFrom-Json).publicKey
    if (-not [string]::IsNullOrWhiteSpace([string]$ClientPublic)) {
        $TempPublic = Join-Path ([IO.Path]::GetTempPath()) ('dtit-client-public-' + [guid]::NewGuid().ToString('N') + '.b64')
        try {
            [IO.File]::WriteAllText($TempPublic,[string]$ClientPublic,[Text.Encoding]::ASCII)
            & $Verifier -private $PrivateKey -public $TempPublic
            if ($LASTEXITCODE -ne 0) {
                Write-Warning 'SIGNING KEY MISMATCH: this Server key does not match the Client trust key embedded in this installation. Do not issue or distribute activation licenses. Update DTIT_LICENSE_PUBLIC_KEY with signing-public.der.b64 from THIS Server, then rebuild matching Client and Server packages.'
            } else {
                Write-Host 'Signing identity verified: Server and Client trust keys match.' -ForegroundColor Green
            }
        } finally {
            Remove-Item -LiteralPath $TempPublic -Force -ErrorAction SilentlyContinue
        }
    } else {
        Write-Warning 'Client public key is empty. Configure DTIT_LICENSE_PUBLIC_KEY and rebuild.'
    }
} else {
    Write-Warning 'Client trust configuration or verifier is missing. License activation cannot yet be verified.'
}
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Cert).Hash
Write-Host ''
Write-Host 'DTIT License Server cryptographic material is provisioned.' -ForegroundColor Green
Write-Host "Stable server name: $ServerName"
Write-Host "Client endpoint: https://$ServerName:8788"
Write-Host "Public signing key (send only to build administrator): $PublicKey"
Write-Host "Public TLS certificate: $Cert"
Write-Host "TLS certificate SHA-256: $hash"
Write-Host 'Never copy signing-private.key or license-server-tls.key to any client.'
Write-Host 'If the server computer name changes, a new certificate and client trust update are required.'
