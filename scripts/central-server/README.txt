DTIT CENTRAL SERVER — FIRST START

1. Run "Start DTIT Central Server" from the Start Menu.
2. The server creates its database, Vault folder, TLS certificate and bootstrap token under:
   C:\ProgramData\DTIT\Central
3. On the server PC, install/trust the public certificate for local administration if you open the UI there:
   central-server.crt
4. Read central-bootstrap.token locally on the server PC. Never send this token over chat or email.
5. On a client PC, copy central-server.crt using a trusted removable drive or another trusted local method.
6. Run install-central-certificate.ps1 on the client PC and type TRUST after checking the certificate fingerprint.
7. Open the DTIT AI REPAIR Client, choose File > Central Server Connection, and enter the stable Windows computer name:
   https://<SERVER-COMPUTER-NAME>:8787
   The certificate includes the Windows computer name and the LAN IP addresses present at first startup. Prefer the hostname: it can keep working when DHCP changes the server IP, provided Windows name resolution works on the LAN. The printed IP URLs are fallback addresses only and may change.
8. Complete first-time setup with exactly one Super Admin account. The setup wizard must not require a fixed number of regular users; create additional users later from Server Manager. User count is configurable and is not limited to five.
9. Keep the server PC awake and connected to the LAN. Use "Stop DTIT Central Server" before maintenance.

The application does not expose SQLite files or the Vault as an SMB share. Do not place the database on a network share.
The initial release runs the server as a managed background process for the signed-in Windows administrator. It is not yet registered as a Windows Service.

10. To inspect current LAN interfaces, hostname resolution, listeners and certificate fingerprint, run "Central Server Network Status" from the Start Menu, or:
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<install-folder>\scripts\Get-DTIT-Central-Network.ps1"
11. The server binds to 0.0.0.0:8787. The License Server binds to 0.0.0.0:8788. DHCP changes do not require changing the bind address. Keep the Windows computer name unchanged and use it as the client endpoint.
12. If clients cannot resolve the computer name, configure name resolution on the LAN/router or use a DNS name that resolves to the server. Do not disable TLS validation or trust an unverified certificate.

13. Certificate renewal / replacement:
    a. On the Server PC, run Export-DTIT-Central-Certificate.ps1 and choose a destination, for example:
       powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<install-folder>\scripts\Export-DTIT-Central-Certificate.ps1" -DestinationPath "$env:USERPROFILE\Desktop\central-server.crt"
    b. Record the SHA-256 fingerprint printed by the script. Verify it with each Client PC administrator using a separate trusted channel (for example, in person).
    c. Copy only central-server.crt to the Client PC. Never copy central-server.key.
    d. On the Client PC, open PowerShell and run:
       powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<client-install-folder>\tools\install-central-certificate.ps1" -CertificatePath "<path-to-central-server.crt>" -ExpectedSha256 "<64-HEX-SHA256>"
    e. The client script refuses a mismatched fingerprint and requires the operator to type TRUST. Then restart DTIT AI REPAIR Client and test the hostname URL.
    f. Keep the old certificate trusted only during a planned overlap. After all clients are migrated, remove the old certificate from CurrentUser\Root by its verified thumbprint using Windows Certificate Manager (certmgr.msc). Do not remove unrelated certificates.
14. If the server certificate or Windows computer name changes, existing clients must verify and trust the new certificate before reconnecting. Do not bypass TLS validation, use curl -k as a client workaround, or trust a certificate based only on a file sent through the same untrusted channel.

15. Backup the Central Server:
    Run PowerShell as Administrator:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<install-folder>\scripts\Backup-DTIT-Central.ps1" -DestinationPath "D:\DTIT-Backups\Central-Backup.zip"
    The utility stops the Central Server before copying SQLite/WAL data and Vault files, creates a SHA-256 manifest, protects the archive ACL, and restarts the server. Store backups on a separate protected disk. The archive contains sensitive database and TLS identity material; restrict access and never email or upload it to public storage.

16. License Server backup/recovery:
    Open Start Menu > DTIT Central Server > Signing Key Backup & Recovery.
    Use "Create Encrypted Full License Backup" to create a separate encrypted archive containing the License database, signing identity and TLS identity. The License Server is stopped and health-checked before its SQLite database is copied; an unhealthy running process blocks backup.
    Store the encrypted archive and its passphrase separately. Use "Verify Full License Backup" to check archive authentication, manifest hashes and the Ed25519 key pair.
    "Restore Full Backup (Fresh Server Only)" is a no-overwrite operation. It refuses to run if the License data directory contains an existing database, signing key or TLS identity. It stages files, applies private-key ACLs, starts the License Server and checks HTTPS health.
    Central and License backups are separate operations and are not an atomic snapshot. Record both timestamps and verify both archives. A successful script run is not a substitute for a restore rehearsal on a separate test Server PC.

17. Restore a verified Central backup (destructive; Administrator only):
    First verify the backup archive and target server identity. Then run:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<install-folder>\scripts\Restore-DTIT-Central.ps1" -BackupPath "D:\DTIT-Backups\Central-Backup.zip" -ConfirmRestore
    Restore verifies every listed file hash before stopping the server. It retains the previous live data directory as a timestamped .pre-restore folder so rollback remains possible. After restore, verify the server health endpoint, user login, product license status, and Vault file hashes before allowing clients to reconnect.
    Do not restore an archive from an untrusted source. A backup contains sensitive authentication and TLS key material.

18. Secure offline Super Admin password recovery:
    Use Start Menu > DTIT Central Server > Recover Super Admin Password, or run:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<install-folder>\scripts\Reset-DTIT-Super-Admin-Password.ps1"
    This operation requires local Windows Administrator access on the Central Server PC. It first creates and verifies a protected backup under C:\ProgramData\DTIT\Backups, then stops Central Server and confirms the exact installed server.exe process is no longer running.
    Enter the new 12-256 character password twice in secure Windows prompts. The password is sent to the local recovery executable through redirected standard input, never command-line arguments or logs.
    Recovery changes only the existing enabled Super Admin password hash, revokes that account's sessions, and appends an audit event. It does not create accounts or change roles, ACL, TLS identity, product-license identity, entitlement or schema.
    The tool fails closed if the database is missing, the Super Admin account/role assignment is ambiguous, or the Central Server process remains active. Afterward it restarts Central Server and verifies HTTPS health. Verify login locally before reconnecting clients.
    Never share passwords, bootstrap tokens, private keys, database files or backup archives through chat/email. Do not delete the database or rerun first-time setup.
19. Verified backup retention (dry-run by default):
    For Central archives:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<install-folder>\scripts\central-server\Invoke-DTIT-Backup-Retention.ps1" -ArchiveType Central -BackupDirectory "D:\DTIT-Backups" -KeepCount 5 -MinimumAgeDays 30
    For encrypted License archives:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<install-folder>\scripts\central-server\Invoke-DTIT-Backup-Retention.ps1" -ArchiveType License -BackupDirectory "D:\DTIT-Backups" -KeepCount 5 -MinimumAgeDays 30
    The script verifies every matching archive before selecting anything for deletion. License verification prompts for each archive passphrase; passphrases are not accepted as command-line arguments or stored. It keeps the newest KeepCount archives and never prunes archives newer than MinimumAgeDays. Default mode is DRY RUN. Only after reviewing the proposed list should an Administrator re-run with -Apply and type the exact deletion confirmation. If any archive fails verification, the entire retention operation aborts without deleting any archive. Keep the Central and License backup files in separate subdirectories when possible, and ensure the backup destination is on a protected separate disk.
20. Read-only Central LAN concurrency rehearsal (PowerShell 7):
    Run from one Windows workstation on the same LAN as the test/staging Central Server:
      pwsh -NoProfile -File "<install-folder>\scripts\central-server\Test-DTIT-Central-LAN-Concurrency.ps1" -BaseUrl "https://central-server-hostname:8787" -Concurrency 50 -RequestsPerClient 5
    The script requires HTTPS with a normally trusted certificate (it does not bypass TLS validation), securely prompts for the Super Admin password, logs in once, keeps the bearer token in memory only, and runs bounded GET requests against /api/central/me, /api/central/sessions?limit=10, /api/central/security and /api/central/audit?limit=10. It does not mutate accounts, ACLs, sessions or Vault data. A confirmation phrase is required before any request is sent. The default maximum failure threshold is 1%; latency and status summaries are printed without credentials or response bodies.
    IMPORTANT: this is 50 simulated concurrent workers from ONE workstation, not proof of 50 separate physical LAN clients. Do not run against production without an approved maintenance window. For the actual 50+ client acceptance gate, distribute authenticated test clients across separate LAN PCs and record per-host results, server CPU/memory, connection saturation, error rate and latency.
21. Required isolated Central + License restore rehearsal (P7 release gate):
    PRECONDITIONS:
      - Use a separate, disposable Windows Server/PC on an isolated test LAN. Never rehearse restore against production or a PC containing live customer data.
      - Match the installed Central/License software versions to the backup's source version. Record Windows build, application commit/version, PowerShell version and disk free space.
      - Prepare two independent backup files and their passphrases using the normal backup procedures. Keep the encrypted License archive passphrase separate from the archive. Keep the Central archive on a protected disk because it is ACL-restricted but not encrypted.
      - Record the current Central and License TLS certificate SHA-256 fingerprints, signing public-key identity, Central user count, role/ACL counts, Vault file count and selected known file hashes from the source. Do not record passwords, bearer tokens or private key contents.
    PREFLIGHT:
      powershell.exe -NoProfile -ExecutionPolicy Bypass -File "<install-folder>\scripts\central-server\Test-DTIT-Coordinated-Recovery.ps1" -CentralBackupPath "D:\DTIT-Backups\Central-Backup.zip" -LicenseBackupPath "D:\DTIT-Backups\License-Backup.dtitlicensebackup" -RecoveryPlanPath "D:\DTIT-Recovery\recovery-plan.json"
      Review the generated plan. Confirm preflight_status=PASS and recovery_semantics=SEQUENTIAL_NOT_ATOMIC. A timestamp skew below 15 minutes is not proof of a consistent snapshot.
    RESTORE:
      - Snapshot the disposable test host before beginning. Ensure the test host has no Central or License data to preserve.
      - Restore Central using Restore-DTIT-Central.ps1 -BackupPath "<Central archive>" -ConfirmRestore. Review its preview and retain the generated .pre-restore directory.
      - Restore License using Restore-DTIT-License-Server.ps1 -BackupPath "<encrypted License archive>" -ConfirmRestore. This is allowed only on a fresh/uninitialized License data root; it must refuse overwrite if any existing License identity/data is present.
      - Start/health-check both services. Confirm HTTPS health with normal certificate validation. Verify the restored Central account login using a controlled test credential, Super Admin role, regular-user role, explicit Vault ACL allow/deny behaviour, selected Vault file hashes, License DB availability, Ed25519 signing public-key identity and TLS certificate fingerprints.
      - Run a product-license verification flow using a non-production test entitlement or approved test fixture. Never activate or consume a production seat merely to test recovery.
    ROLLBACK / EVIDENCE:
      - If any check fails, stop both services and revert the disposable host to its pre-rehearsal snapshot. Do not improvise a cross-service live rollback; the current two restores are sequential and not atomic.
      - Preserve the recovery plan, script logs, redacted health outputs, before/after counts and hashes, restore duration, failure/rollback result and operator/date in a restricted evidence folder.
      - Repeat the rehearsal from a clean snapshot after fixing any failure. Require a second successful rehearsal before marking P7 complete.
    P7 ACCEPTANCE: Both data sets restore on a clean separate host, Central accounts/ACL/Vault data and License signing/TLS identities validate, service health passes, no production identity is changed, and rollback to the pre-rehearsal host snapshot is demonstrated.
    This is an operator-run gate. The repository CI cannot prove a restore on your physical Windows Server; do not mark P7 complete until evidence from the isolated rehearsal is reviewed.

22. Distributed 50+ physical LAN-client acceptance test (PowerShell 7):
    a. Copy the current scripts/central-server folder to each of at least 50 separate Windows PCs on the same test LAN. Synchronize the test window and ensure each PC uses its own unique Windows computer name. Use a dedicated, least-privilege test account only if the API grants the required read-only telemetry permissions; otherwise use the approved Super Admin test credential under controlled handling. Do not share passwords in files or scripts.
    b. On EACH PC, run one worker and save a uniquely named JSON evidence file to a local protected folder:
       pwsh -NoProfile -File ".\Test-DTIT-Central-LAN-Concurrency.ps1" -BaseUrl "https://central-server-hostname:8787" -Concurrency 1 -RequestsPerClient 20 -ClientId "$env:COMPUTERNAME" -EvidencePath "$env:ProgramData\DTIT\LoadEvidence\$($env:COMPUTERNAME).json"
       Each run prompts for credentials and target confirmation. The JSON contains endpoint, HTTP status and latency measurements only; it does not contain passwords, bearer tokens or response bodies. Collect each JSON file using an approved protected local method.
    c. On the evidence coordinator PC, place all client JSON files into one folder and run:
       pwsh -NoProfile -File ".\Measure-DTIT-Central-LAN-Distributed-Evidence.ps1" -EvidenceDirectory "D:\DTIT-LAN-Evidence" -MinimumClients 50 -MaxFailurePercent 1 -ReportPath "D:\DTIT-LAN-Evidence\distributed-report.json"
       The aggregator requires at least 50 distinct client IDs AND 50 distinct physical machine names, one common target, one-worker physical-client evidence and internally consistent request counts. It rejects duplicates, mixed targets and malformed reports.
    d. During the synchronized run, record Central Server CPU, memory, disk I/O, network throughput, active TCP connections, process restarts and server-side error logs. Attach time-aligned, redacted measurements to the report. Client-side latency alone is not a complete scale acceptance.
    e. Acceptance target: at least 50 distinct physical PCs, all evidence from the same approved staging target/test window, overall HTTP failure rate <=1%, no server crash/restart, no authentication/ACL regression, and documented server resource headroom. Investigate and repeat if any criterion fails.
    This is a physical-client evidence workflow, not a remote execution tool. It does not automatically access or configure other PCs and does not itself perform the 50-device test.

23. Distributed LAN evidence validation:
    The aggregator rejects malformed JSON, non-physical/simulated worker evidence, duplicate client IDs, duplicate machine names, mixed Central Server targets, invalid timestamps, request detail/counter mismatches, inconsistent per-client failure percentages, and evidence sets spanning more than the configured time window (default 2 hours). It computes aggregate failure rate from request-level status codes, not client-supplied totals alone. Functional regression tests run in the Windows validation workflow.
    Example coordinator command with a 2-hour synchronized evidence window:
      pwsh -NoProfile -File ".\Measure-DTIT-Central-LAN-Distributed-Evidence.ps1" -EvidenceDirectory "D:\DTIT-LAN-Evidence" -MinimumClients 50 -MaxFailurePercent 1 -MaxEvidenceWindowHours 2 -ReportPath "D:\DTIT-LAN-Evidence\distributed-report.json"

22. AUTOMATIC LAN SERVER DISCOVERY (CLIENT PC)
- Run Discover-DTIT-Central-Server.ps1 from a Windows PowerShell session on the Client PC.
- The script detects active IPv4 adapter subnets with a default gateway and scans only local prefixes up to 510 hosts each. Broad networks are skipped rather than exhaustively scanned.
- It probes TCP 8787 (Central) and 8788 (License), then checks the expected HTTPS health endpoint using the Windows certificate trust chain. It never disables certificate validation.
- A TCP listener is only a candidate. Use recommended URLs only when the matching trusted HTTPS health check succeeds.
- Optional evidence output: add -ReportPath <new-json-file-path>. Existing report files are never overwritten.
- This is LAN endpoint discovery, not authentication or automatic trust enrollment. It does not install certificates, bypass hostname/SAN checks, create accounts, or transmit credentials.
- The current script is an operator/client-side discovery utility. The desktop Client UI must still integrate this discovery flow and present the verified server choice before connection; CI syntax validation alone does not prove Client UI integration.
- Discovery requires Windows networking cmdlets and may be blocked by VLAN isolation, firewall rules, Wi-Fi client isolation, or disabled name resolution.
