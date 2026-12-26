# DTIT Central Server — Dynamic LAN + Secure Remote Access Plan

Date: 2026-12-26
Base branch: fix/license-studio-manager-offline-activation

## Objective

Run one persistent DTIT Central Server on the user's laptop across Home and Office networks. Support:
1. Dynamic LAN address changes with automatic client rediscovery/reconnect.
2. Secure remote access for approved clients when the laptop and client are on different networks.
3. Preserve the current server installation, account database, library data, license database, license signing identity, and TLS identity.

## Existing source findings

- Central Server binds to 0.0.0.0:8787; License Server uses TCP 8788.
- scripts/central-server/Get-DTIT-Central-Network.ps1 already reports current IPv4 addresses, hostname URL and listener status. It advises clients to use the machine hostname, not a DHCP address.
- The central TLS certificate is persisted at %ProgramData%\DTIT\Central\central-server.crt and its private key at central-server.key.
- src/backend/centraltls/tls.go creates the certificate once, with the machine hostname, localhost and IP addresses present at first creation. Existing certificate/key pairs are reused; partial pairs are refused.
- Therefore, replacing the certificate on every network change is prohibited. IP URLs can fail certificate hostname validation when DHCP changes. Prefer a DNS hostname already present in the existing certificate SAN.
- Current Server start script uses DATA_DIR=%ProgramData%\DTIT\Central and LIBRARY_DIR=%ProgramData%\DTIT\Central\Vault by default, but the user's log shows stale configured library root I:\b\out2 and fallback to DataRoot. This must be repaired through a deliberate Library Root setting, not by silently changing or deleting user data.

## Target architecture

### A. Stable server identity
- Keep the laptop's existing Windows computer hostname as the canonical service name, provided it is present in the existing central TLS certificate SAN.
- Clients store the canonical HTTPS URL (https://<existing-certified-hostname>:8787) as the server identity, not a raw DHCP IP.
- License API continues on 8788 with its own existing certificate/trust identity.
- Never regenerate or replace either TLS identity automatically.
- On startup, validate certificate expiry, key-pair match, hostname SAN and client trust status. If hostname is not present in SAN, stop and request a planned certificate migration with explicit re-trust; do not bypass TLS validation.

### B. Home/Office LAN discovery
- Add a server discovery beacon on the local subnet using DNS-SD/mDNS service advertisement (e.g. _dtit-central._tcp) with service metadata limited to hostname, port, protocol version and a random non-secret instance ID.
- Add a client discovery flow: query mDNS, verify the discovered hostname against the pinned/trusted TLS identity, then call HTTPS /api/health before offering connection.
- Add manual hostname entry and last-known hostname fallback.
- IP address is only a transient connection result; do not persist it as the server identity.
- Discovery is same-L2/subnet only; routers commonly block multicast. Provide a clear manual hostname fallback.
- Reconnect with bounded exponential backoff and jitter; stop retrying while offline and resume on network-change events. Avoid 2-second infinite request loops.

### C. Secure remote access
- Use a private, authenticated VPN overlay between approved Client PCs and the laptop (preferred: organization-managed WireGuard/Tailscale-class private mesh).
- Do not expose TCP 8787/8788 directly to the public Internet; do not add public router port-forwarding or unauthenticated relay.
- Configure VPN DNS so the same canonical hostname already present in the TLS SAN resolves to the laptop's VPN address for remote clients. This preserves TLS hostname validation without changing the current certificate.
- If VPN DNS cannot safely resolve the existing certified hostname, remote access must remain disabled until a planned TLS identity migration is approved and clients are re-trusted. Do not silently disable certificate verification.
- Keep central API authentication/RBAC and license authentication in force over VPN. VPN membership is an additional network boundary, not a replacement for application login.

### D. Network profiles and Manager UI
- Add Home/Office/Remote status profiles as connection profiles only; they must not change the Server's data directory, DB paths, signing keys or TLS files.
- Manager shows active interface, current IPv4 addresses, canonical hostname, LAN discovery status, VPN status, API health, License API health and last successful health-check time.
- Add Copy Client URL and Network Diagnostics actions.
- Bind server to all interfaces only while Windows Firewall restricts 8787/8788 to Private LAN and approved VPN interface/subnets. Public network profiles remain blocked.
- Firewall rules are explicit, idempotent, logged and reversible; do not disable Windows Firewall.

### E. Library root persistence
- Introduce/repair one explicit server-side Library Root setting stored in the existing central config.
- On invalid path, show a clear warning and preserve the configured path; do not silently scan the DataRoot or report an empty library as healthy.
- Provide a folder picker and a Validate/Save action in Manager.
- Recommended stable local path: D:\DTIT_Data\Library (or another existing local data volume selected by the owner). Do not assume D: exists; validate before saving.
- Keep Library files separate from database, logs, backup and secrets.
- Never move or delete the existing I:\b\out2 content automatically.

## Implementation phases

### NET-1 — Identity and certificate audit
- Read current hostname and inspect SANs of existing central-server.crt and license certificate.
- Confirm existing client certificate trust and expiry.
- Test the canonical hostname resolves locally and on the home/office LAN.
- Add tests proving no cert/key regeneration on DHCP or interface changes.

### NET-2 — Dynamic LAN discovery
- Implement DNS-SD/mDNS advertisement and client discovery with versioned TXT metadata.
- Verify TLS hostname and /api/health after discovery.
- Add manual hostname fallback and bounded reconnect.
- Add network-change handling and clear UI states: Discovering, Connected, Offline, Authentication Required, Certificate Untrusted.

### NET-3 — Remote VPN profile
- Document/install an approved private VPN overlay on server and authorized clients.
- Configure split DNS for the existing certified hostname to resolve to VPN address remotely.
- Verify 8787/8788 only reachable from LAN/VPN; block public interface access.
- Verify API RBAC and license validation remain mandatory.

### NET-4 — Manager diagnostics and firewall
- Show interfaces, canonical host, discovery, VPN, ports, TLS and health status.
- Add idempotent Private-LAN/VPN firewall rules and diagnostics.
- Do not alter unrelated firewall rules.

### NET-5 — Library Root correction
- Inspect current configured root I:\b\out2 and whether it exists/is mounted.
- Let owner select an existing local folder; validate read/write access for service identity.
- Preserve existing file inventory and database indexes; perform a controlled rescan only after approval.
- Report actual indexed file count and scan root.

### NET-6 — Validation and release
- Unit tests for discovery parsing, hostname validation, reconnect backoff, network changes, TLS SAN checks and firewall policy.
- Integration tests for Home LAN, Office LAN, DHCP address change, VPN remote connection, VPN disconnected, certificate mismatch, API unauthorized and License API.
- Verify existing central DB, databank DB, PDF index DB, license DB, signing key, central TLS key/cert and Library file hashes before/after.
- Build matching Server and Client installers from one successful CI run.
- Stage on test Client first; deploy to production laptop only after backup and successful tests.

## Acceptance criteria

- Same laptop Server remains the single authoritative instance at Home and Office.
- Client reconnects after DHCP/network change without changing the saved server identity.
- Remote approved Client can connect over VPN using the same certified hostname.
- Public Internet cannot directly reach 8787/8788.
- Existing TLS identity and license signing identity remain unchanged.
- License DB, active entitlements, account DB, library files and indexes remain intact.
- An invalid Library root is shown as a configuration error, never silently presented as an empty healthy library.

## Current known issue to fix during NET-5

The uploaded central-server-error.log reports configured library root I:\b\out2 inaccessible, then scanner falls back to C:\ProgramData\DTIT\Central and finds zero files. This is independent of the Server's earlier 8787 shutdown. The same log shows the Server did start successfully on 0.0.0.0:8787 at 09:47:48 and received a termination signal at 09:51:24. Investigate the Manager/service lifecycle separately from network discovery.
