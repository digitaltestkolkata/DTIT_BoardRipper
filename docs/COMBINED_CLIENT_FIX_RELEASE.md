# Combined Client Fix Release

Target branch: `fix/combined-client-auth-bios-backend`
Base: `a4a43f0cdad5468ca80fea0106fecf6b882ecce8`

## Mandatory scope

- [ ] Electron backend/sidecar lifecycle: startup, readiness, crash reporting, reconnect, endpoint selection.
- [ ] BIOS `.bin` classification and file routing; never mutate original bytes.
- [ ] BIOS/Firmware Viewer integration for verified/supported ROM inputs.
- [ ] Mandatory Electron Client login using the existing Central LAN authentication service and account store.
- [ ] Server-side Super Admin / regular-user authorization for every protected API.
- [ ] Secure session expiry, logout, revocation, and restart restoration; no plaintext password storage or offline auth bypass.
- [ ] Windows Client EXE and installer rebuild.
- [ ] Windows 10/11 regression verification.

## Release gates

1. Trace and reproduce each reported failure before changing implementation.
2. Add focused regression tests for each fix.
3. Confirm Browser and Electron authenticate against the same Central LAN server and share role policy.
4. Confirm unauthenticated, expired, and revoked sessions cannot access protected Library/index/file APIs.
5. Confirm BIOS ROM inputs do not enter the BoardView parser unless content-based identification explicitly establishes a supported BoardView format.
6. Preserve original files byte-for-byte.
7. Require CI success and real Windows 10/11 runtime evidence before declaring the release complete.

## Constraints

- Do not create a separate Client user database.
- Do not weaken TLS validation or suppress backend errors to show a false Connected state.
- Do not remove or bypass licensing, Central Auth, or server-side ACL enforcement.
- Do not claim build/runtime completion until artifacts and test evidence exist.

## Current status

Branch created from the recorded base commit. Implementation and verification remain pending.
