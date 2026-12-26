# DTIT LAN-only deployment — 50+ Client PCs

Date: 2026-12-26
Branch: feature/dtit-lan-only-50plus

## Confirmed deployment profile

- Network transports: Wi-Fi and Ethernet on the same local network.
- Scale target: 50+ Client PCs.
- Remote access: explicitly out of scope and must remain disabled.
- Central API: TCP 8787.
- License API: TCP 8788.
- Existing authentication, roles, RBAC, TLS, license identity, databases and Vault remain authoritative.

## Architecture

One Windows Central Server is the authoritative host. Client PCs connect over the same routed LAN using the existing certified Windows hostname URL. Server and clients may use wired Ethernet or Wi-Fi. For 50+ clients, wire the server to the switch where possible, use managed/business-grade Wi-Fi, disable guest/client isolation for the trusted workstation VLAN, and keep all clients on the permitted server subnet.

No VPN, Dynamic DNS, public relay, cloud tunnel, router port-forwarding or public API endpoint is part of this deployment.

## Implemented in this branch

1. Added `scripts/central-server/Test-DTIT-Central-LAN.ps1`, a read-only diagnostic for adapters, IPv4 addresses, listeners, hostname resolution, existing certificate metadata, local API health and LocalSubnet firewall scope.
2. Added a Start Menu shortcut, "Test DTIT Central LAN", to the Central Server installer.
3. Updated the License API firewall setup so TCP 8788 is scoped to `LocalSubnet` on all Windows profiles. This avoids a false lockout caused solely by a Public profile classification while retaining the LocalSubnet address restriction.
4. Kept the Central API firewall scoped to `LocalSubnet`; it is not opened to arbitrary remote addresses.
5. Added a Go DNS-SD responder in Central Server mode for `_dtit-central._tcp.local`; it advertises only the canonical machine hostname, HTTPS port and protocol metadata (no IP address or credentials).\n6. Added Client-side mDNS query support and a **Find Server on LAN** action in Central Connection. Discovered candidates are not shown as usable until Electron HTTPS validation succeeds for `/api/health` with the existing trusted certificate.\n7. Added a LocalSubnet-only inbound UDP 5353 firewall rule for mDNS and included it in LAN diagnostics.\n8. Added Go unit coverage for DNS-SD response metadata.\n9. No database, Library, TLS certificate/key, license signing key, license DB or user account data is modified by discovery.
10. Added LAN-3 Client network-interface change detection (5-second polling), system-resume detection, bounded HTTPS health probes and exponential retry (1s to 30s maximum).
11. Transient Central Client main-frame load failures no longer open a blocking error dialog; the Client retries the configured hostname and restores the page only after trusted HTTPS health succeeds.
12. Reconnect probes have a 5-second timeout, and monitoring timers/listeners are stopped when the app exits.
13. Added a Client-side Central Connection Status indicator showing Connected/Connecting/Reconnecting, configured hostname, last successful connection time, retry count, next retry countdown and most recent network-change time. Status is read-only and does not expose credentials or tokens.
14. Added LAN-5 read-only diagnostics for the configured hostname: active non-loopback adapters, DNS resolution, fixed TCP reachability checks for 8787/8788, TLS certificate/hostname validation for both ports, and mDNS discovery. Diagnostics have bounded connection timeouts and an exportable JSON report that excludes credentials, tokens, private keys and database paths.

## Important implementation boundary

LAN-2 mDNS advertisement and discovery plus LAN-3 network-change detection/reconnect code are committed. The Client watches network-interface changes every 5 seconds and checks again after system resume. When Central is unreachable, HTTPS health checks retry with exponential backoff capped at 30 seconds and a 5-second request timeout. A transient initial page-load failure does not block the user with an error dialog; the Client restores the configured hostname page after TLS-validated health returns. It does not switch to an IP address, bypass TLS, or silently fall back to local mode. Manual hostname entry remains the fallback when multicast is blocked.

The monitor intentionally does not force-reload an already loaded Central workspace after a background health failure, avoiding loss of unsaved UI state. Normal in-page API recovery remains dependent on the frontend's own request handling.

## Security requirements

- Windows Firewall inbound rules for 8787 and 8788 must be limited to `LocalSubnet`.
- Do not create router port-forwarding rules.
- Do not share the Vault or SQLite database as an SMB folder.
- Continue enforcing DTIT application login and server-side RBAC.
- Do not replace the existing central TLS keypair or license signing key during network setup.
- Do not change data paths, move files, reset users, recreate DBs or rescan the Library automatically.
- Wi-Fi guest networks and AP/client isolation must not be used for trusted Clients.

## 50+ client acceptance tests

- 50+ clients can resolve the certified server hostname on the same LAN.
- Each client reaches TCP 8787 and, where required, TCP 8788.\n- UDP 5353 discovery works on approved wired and Wi-Fi segments without crossing guest/VLAN boundaries.\n- Discovery candidate is rejected when hostname TLS validation fails or `/api/health` is not healthy.
- Client detects adapter/IP changes within approximately 5 seconds and rechecks the configured hostname.
- After sleep/resume or temporary Server outage, Client retries with 1s, 2s, 4s... capped at 30s; probes time out within 5 seconds.
- A failed initial page load recovers automatically after trusted HTTPS health returns, without switching to local mode.
- Client status indicator reports connection state, hostname, last successful connection, retry count and next retry countdown.
- LAN diagnostics test only the configured hostname and fixed DTIT ports 8787/8788; TLS validation remains enabled and the JSON report contains no credentials or secrets.
- Client certificate validation succeeds without bypass flags.
- Unauthenticated requests remain rejected and role permissions remain enforced.
- A DHCP address change does not change the saved hostname identity.
- Server remains unavailable from a non-local/public source; no router forwarding exists.
- Both Wi-Fi and Ethernet clients can connect when attached to the approved LAN.
- Disconnect/reconnect does not create duplicate users, sessions or Library records.
- Diagnostics accurately report listener, TLS and firewall state.
- Existing databases, active licenses, signing identity, TLS identity and Library hashes are unchanged before and after deployment.

## Release gate

Build and install the Server and Client from the same successful CI revision. Run a small pilot (one wired Client and one Wi-Fi Client), then load-test with 50+ clients before production rollout. The current commits are not release artifacts and do not establish that mDNS/reconnect has passed Windows network testing or that the 50+ concurrency target has passed.
