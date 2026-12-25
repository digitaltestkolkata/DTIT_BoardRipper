# DTIT Repair AI — Central RBAC Implementation Audit

Branch: feature/dtit-central-rbac-hardening
Base: feature/dtit-central-lan-p0
Audit date: 2026-12-26

## Preservation constraints

- Preserve the existing Go net/http backend, SQLite central account/session store, Electron + React/Vite client, and current central-server deployment boundary.
- Keep product licensing, trial/activation, signing keys, offline entitlement, and license database independent from account RBAC.
- Keep existing API contracts unless a narrowly scoped, backward-compatible change is required.
- Keep server-side authorization authoritative. Client UI visibility is not a security boundary.
- Keep Vault files on server-local NTFS and serve them through authorized APIs; do not expose database files or the Vault root as an SMB share.

## Existing implementation found

- Central account bootstrap and login/session flow in src/backend/centralauth/auth.go.
- Argon2id-backed account handling, opaque bearer sessions, expiry and revocation.
- Role/permission schema and permission catalogue in src/backend/centralauth/admin.go.
- Per-user/per-role Vault ACLs with inherited paths in src/backend/centralauth/acl.go.
- Default-deny central API middleware and route-to-permission mapping in src/backend/centralauth/auth.go.
- Existing Super Admin GUI in src/frontend/src/components/CentralAdminPanel.tsx for accounts, custom roles, permission assignment, Vault ACLs, folder operations and audit.
- Existing Client login/setup and Authorization header injection in src/frontend/src/components/CentralAuthGate.tsx.

## Confirmed authorization behavior relevant to current 403 report

- GET /api/config maps to settings.view.
- The seeded default user role currently receives session.view, session.logout, vault.read, databank.view, boardview.view, and pdfindex.view; it does not receive settings.view.
- GET /api/databank/preview/{id} is covered by the /api/databank/ permission family and maps to databank.view.
- Unclassified API routes are denied by the central middleware.
- GET /api/config currently returns all stored configuration plus the effective scan-root path. Therefore, do not grant settings.view to every user until the configuration payload is reviewed and split into safe client-readable settings versus administrator-only settings.
- The user's DevTools screenshot shows a 403 for /api/config and a 403 request displayed as preview, but the exact preview Request URL and Response body have not yet been captured. Do not assume that the preview 403 has the same cause.

## Implementation phases

### RBAC-1 — Route and data classification
- Inventory every API route registered in src/backend/main.go.
- Classify each route as public health/bootstrap, authenticated read, permission-gated operation, Super Admin-only operation, or disabled in Central Server mode.
- Verify all frontend API calls against the route policy table.
- Add tests for every registered route family, including databank preview streaming and configuration reads.

### RBAC-2 — Safe configuration access
- Identify every key returned by AllConfig() and classify it.
- Keep sensitive paths and administrator-only settings out of regular-user responses.
- Preserve existing local/standalone behavior.
- If the client needs a safe configuration subset, expose it through a backward-compatible, explicitly allowlisted response for regular users.
- Keep configuration writes Super Admin-only unless a separate permission is intentionally granted.

### RBAC-3 — Role and account management
- Preserve current account and custom-role UI.
- Verify role assignment, disabled-account enforcement, password reset, and session revocation.
- Keep Super Admin protected from demotion/deletion and prevent custom roles from acquiring Super Admin authority.
- Decide and enforce whether any custom role may manage regular accounts; never infer admin rights from a role label alone.

### RBAC-4 — Vault ACL and copy controls
- Verify path normalization, traversal rejection, deny precedence, inheritance and per-file authorization.
- Audit metadata search, preview, open, download, upload, modify, delete and folder operations independently.
- Keep download/export as distinct permissions.
- Apply no-cache controls and ensure audit records never contain passwords, raw bearer tokens or file contents.

### RBAC-5 — Client integration
- Verify login, session restore, logout, expiry, role-change revocation and disabled-user handling.
- Ensure all API calls consistently use the central Authorization mechanism.
- Display actionable 401 versus 403 messages; do not report authorization denial as backend-unreachable.
- Keep local/standalone mode isolated from Central LAN Mode and never silently fall back to local data.

### RBAC-6 — Verification and release
- Go unit tests and race tests for central auth, middleware, ACL and handlers.
- Frontend typecheck, unit tests and Playwright tests for Super Admin, custom roles and regular users.
- Windows Server + Client runtime tests on LAN, including direct API bypass attempts.
- Verify existing license DB, signing keys, offline license and user data survive upgrade.
- Build Server and Client installers only after tests pass; artifact availability is not proof of LAN commissioning.

## Immediate diagnostic still required

For the observed preview 403, capture the selected request's full Request URL and Response body (with Authorization/Cookie values hidden). This is necessary to distinguish a route-policy denial from Vault ACL, entitlement, or handler-level denial. No authentication bypass or blanket permission grant is acceptable as a fix.
