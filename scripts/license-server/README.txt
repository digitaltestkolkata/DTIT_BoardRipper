DTIT LICENSE SERVER — WINDOWS LAN SETUP

ARCHITECTURE
  Central Server: HTTPS TCP 8787
  License Server: HTTPS TCP 8788
  Both services run on the Main Windows Server PC.
  Firewall rules are restricted to the Windows Private profile and LocalSubnet.

FIRST-TIME SETUP (MAIN SERVER PC)
1. Install DTIT Central Server Setup as Administrator.
2. Set the Main Server PC network adapter to a stable/reserved LAN IPv4 address.
3. From Start Menu, run "Initialize DTIT License Server" as Administrator.
4. Enter the stable LAN IPv4 address when prompted.
5. The wizard creates:
   - signing-private.key (Ed25519; server only)
   - signing-public.der.b64 (public key; may be supplied to the build administrator)
   - license-server.crt (public TLS certificate)
   - license-server-tls.key (TLS private key; server only)
6. Compare and record the displayed TLS certificate SHA-256 fingerprint.
7. Prefer the stable Windows computer name for the desktop URL:
   - DTIT_LICENSE_SERVER_URL = https://<SERVER-COMPUTER-NAME>:8788
   - A current preferred LAN IPv4 is also added to the SAN when available.
   The URL hostname or IP must exactly match a DNS/IP SAN in the certificate.
8. Keep signing-private.key and license-server-tls.key on the Main Server PC only.
9. The graphical initialization wizard starts the License Server automatically after provisioning.
10. The Central Server is started automatically by the Server Setup installer; use Start Menu controls only for manual restart.

CLIENT PC CERTIFICATE TRUST
1. Copy only license-server.crt from the Main Server PC using a trusted local method.
2. Compare its SHA-256 fingerprint with the value recorded on the Main Server PC.
3. On the client PC, open Start Menu > DTIT AI REPAIR > Trust DTIT License Server Certificate. Select the public .crt file and approve only after its SHA-256 fingerprint exactly matches the value shown on the Server PC.
4. Install the DTIT Repair AI Client. Set the License Server Address to https://<SERVER-COMPUTER-NAME>:8788 (for this server, https://MAX:8788).
5. Confirm https://<stable-server-ip>:8788/health returns status=ok.

ACTIVATION KEY ISSUANCE (SERVER PC ONLY)
1. Open Start Menu > DTIT Central Server > Create DTIT Activation License.
2. The tool derives the public key from the server-only private key and compares it with the public key embedded in this Client release.
3. Issuance proceeds only when the verifier reports MATCHED and both SHA-256 fingerprints are shown. MISMATCH, missing configuration, or verifier errors abort issuance.
4. Choose standard, professional, or enterprise; enter validity days (0 = perpetual) and maximum devices.
5. The generated key is displayed once. The database stores only its SHA-256 hash.
6. Blank installation fingerprint means first successful activation binds the license to that device. Device count is enforced by the license database.
7. Central Administration in the browser manages LAN accounts and Vault permissions; it is not the product-license issuer.


UNIFIED SIGNING AUTHORITY (IMPORTANT)
- DTIT Repair AI online activation tokens and offline .dtitlic files must be signed by the same Ed25519 identity trusted by the Client build.
- The authoritative production private key is the existing C:\\ProgramData\\DTIT\\License\\signing-private.key on the Main Server PC.
- In Owner License Studio, the Server / Owner signing key field defaults to that file. Keep it selected for offline .dtitlic generation.
- The "Generate separate legacy key" button creates a DIFFERENT identity. Do not use that key for production DTIT Repair AI licenses or it will cause a public-key mismatch.
- The matching public key is C:\\ProgramData\\DTIT\\License\\signing-public.der.b64. Copy only this public key into GitHub Actions secret DTIT_LICENSE_PUBLIC_KEY.
- Rebuild the Client and Server packages after updating the secret. Do not replace the Server private key.

KEY MISMATCH RECOVERY (NO PRIVATE KEY SHARING)
1. On the Main Server PC, open Initialize DTIT License Server in the Central Server Manager.
2. Run Initialize / Verify Setup if initial provisioning has not completed.
3. Click Copy Public Signing Key. This copies only ProgramData\\DTIT\\License\\signing-public.der.b64.
4. In GitHub repository Settings > Secrets and variables > Actions, create/update DTIT_LICENSE_PUBLIC_KEY with that exact Base64 public key value.
5. Do not change or regenerate signing-private.key. Never place it in GitHub, a Client PC, or chat.
6. Run the Windows Desktop Build workflow again. Install the newly built LAN Server package and matching Client build; both must come from the same successful build run.
7. On the Server PC, open Create Activation License and click Verify signing key. Proceed only when both fingerprints match and RESULT is MATCHED.
8. If the public key was already set in the secret, compare its value locally with signing-public.der.b64; do not post either value publicly. A mismatch means the Client was built with a different signing identity.

Existing installations keep their original signing key. Never regenerate a production signing key as a shortcut to fix a mismatch; doing so can invalidate existing activation licenses.

KEY-PAIR RELEASE REQUIREMENT
The server signing pair created during initialization must match the public key embedded in the Client build. The installer includes a verifier and the issuer script fails closed if the keys do not match. A build without DTIT_LICENSE_PUBLIC_KEY cannot issue activation licenses. Do not distribute activation keys until the actual Client build has been installed and tested.

FULL LICENSE SERVER BACKUP & FRESH-SERVER RESTORE
1. Open Start Menu > DTIT Central Server > Signing Key Backup & Recovery.
2. Select "Create Encrypted Full License Backup". The tool verifies the License Server process and refuses to copy a running-but-unhealthy database.
3. The License Server is stopped for the database snapshot, then restarted and health-checked. The encrypted archive includes dtit-licenses.db, any SQLite sidecars present, signing-private.key, signing-public.der.b64, license-server.crt and license-server-tls.key.
4. Choose a unique passphrase of at least 16 characters. Store the encrypted archive offline and the passphrase separately. The archive uses AES-256-CBC + HMAC-SHA256 with PBKDF2-SHA256.
5. Use "Verify Full License Backup" to authenticate/decrypt the archive, validate every manifest hash and length, and verify the Ed25519 signing key pair without changing live data.
6. "Restore Full Backup (Fresh Server Only)" is intentionally no-overwrite. It refuses if any existing License database, key or certificate is present. It validates the archive, stages the files, applies restricted ACLs, starts the License Server and checks HTTPS health. It is not a replacement/rotation workflow for an existing production identity.
7. Central and License backups are separate operator steps; they are not an atomic cross-service snapshot. Record both backup timestamps and keep both archives protected.
8. A successful backup/restore script run is not a substitute for a documented recovery rehearsal on a separate Windows Server test installation.

KEY SECURITY
- Never copy signing-private.key or license-server-tls.key to a client PC, repository, build artifact, or chat.
- Never put the private signing key in GitHub Actions secrets or variables.
- Only the public Ed25519 key belongs in DTIT_LICENSE_PUBLIC_KEY.
- Keep ProgramData\DTIT\License backed up securely. Back up private keys encrypted and offline.
- The server must not be exposed on a public/WAN interface.
- Do not use the Central Server bootstrap token as a product activation key.

DATA
  C:\ProgramData\DTIT\License\dtit-licenses.db
  C:\ProgramData\DTIT\License\Logs\

This package creates the LAN License Server runtime and cryptographic provisioning tools.
The final client activation flow must still be validated against the actual installed Windows
certificate trust store, the actual LAN IP, and a real activation key. A successful CI build
does not by itself prove live activation or Central account provisioning.
