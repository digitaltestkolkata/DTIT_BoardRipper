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

## Important implementation boundary

This is the LAN deployment foundation, not a claim that full client-side mDNS discovery is already implemented. Existing clients can use the certified hostname endpoint. The next application-code phase must implement DNS-SD/mDNS advertisement and discovery, validate the discovered hostname against the existing trusted TLS certificate, then require a successful HTTPS `/api/health` check before offering the server. Manual hostname entry remains the fallback because some access points suppress multicast.

The next phase must also add network-change notifications and bounded reconnect/backoff. It must not persist DHCP IP addresses as the server identity and must not disable TLS verification.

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
- Client certificate validation succeeds without bypass flags.
- Unauthenticated requests remain rejected and role permissions remain enforced.
- A DHCP address change does not change the saved hostname identity.
- Server remains unavailable from a non-local/public source; no router forwarding exists.
- Both Wi-Fi and Ethernet clients can connect when attached to the approved LAN.
- Disconnect/reconnect does not create duplicate users, sessions or Library records.
- Diagnostics accurately report listener, TLS and firewall state.
- Existing databases, active licenses, signing identity, TLS identity and Library hashes are unchanged before and after deployment.

## Release gate

Build and install the Server and Client from the same successful CI revision. Run a small pilot (one wired Client and one Wi-Fi Client), then load-test with 50+ clients before production rollout. The current commits are not release artifacts and do not establish that mDNS has passed Windows network testing or that the 50+ concurrency target has passed.
