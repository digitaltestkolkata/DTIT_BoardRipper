# DTIT Central Administration v2 — Enterprise Upgrade Plan

Status: Approved implementation plan
Design direction: Modern enterprise administration workspace
Scope: P0–P8
Base: `fix/standalone-no-central-login` at `94e4e0c991d3c1027683f92f3ec29b4d70e7c941`

## 1. Preservation contract

This upgrade is additive and must preserve the existing Central LAN security and data model.

- Preserve existing user IDs, usernames, password hashes, enabled state, role IDs, permission keys, user-role assignments, sessions, and session revocation semantics.
- Preserve existing Vault ACL rows, subject identifiers, inheritance, and the current explicit-deny precedence.
- Preserve the current SQLite database files and migration history. No reset, replacement, destructive migration, or silent data relocation.
- Preserve the Central TLS certificate and private key, trust/hostname validation, and certificate identity.
- Preserve product licensing, entitlement records, activation state, signing keys, and offline verification.
- Keep authorization server-side. UI visibility is never an authorization boundary.
- Do not expose bearer tokens, password hashes, private keys, bootstrap secrets, or raw credential material in UI, exports, or logs.
- No public/cloud exposure; Central LAN remains LAN-only.

## 2. Target navigation

Modern responsive administration workspace with a persistent navigation rail, page header, health summary, contextual actions, searchable tables, clear empty/loading/error states, and accessible keyboard navigation.

1. Overview
2. User Management
3. Roles & Permissions
4. Vault Access (ACL)
5. Audit Center
6. Active Sessions
7. Security Center
8. Server Management
9. Backup & Recovery
10. System Policies

The current administration functions remain available during migration. New navigation must not remove or silently change existing controls.

## 3. Phased implementation

### P0 — Admin shell and user management
- Establish modern responsive layout and section navigation.
- Add user search, role/status filters, profile summary, last-login only if a trusted server field exists, and safe account actions.
- Protect the Super Admin account from ordinary disable/delete actions.
- Retain the existing 12–256 character password policy and session-revocation behaviour.
- Do not fabricate unsupported user telemetry.

### P1 — RBAC
- Permission catalogue grouped by domain.
- Role template/clone only where backend semantics support it.
- Compare roles and preview effective permissions.
- Keep immutable system role protections and server-side default-deny enforcement.
- Add tests for privilege escalation and protected-role mutation.

### P2 — Vault ACL
- Explain path scope, inheritance, Allow/Deny and effective access.
- Add a read-only access preview only after a server-authoritative evaluator endpoint is implemented.
- Detect conflicting rules without changing current evaluation semantics.
- Wildcard ACL edits require explicit impact confirmation.
- Preserve every existing ACL row.

### P3 — Audit Center
- Server-side filtering, bounded pagination, date range, action/result filters.
- Export only the filtered authorized result set.
- Audit export and administrative mutations.
- Never allow ordinary admins to edit/delete audit history.
- Add indexes only after query plans and existing data are inspected.

### P4 — Active Sessions
- Add a server-authoritative, Super Admin-protected session inventory with safe metadata.
- Support targeted revocation and revoke-all for a user.
- Never return raw tokens or token hashes.
- Preserve existing session lifetime and authentication contract unless separately approved.

### P5 — Security Center
- Summarize login failures, lockouts, privileged changes and policy state using existing trusted telemetry.
- MFA is a readiness/design item until a complete enrollment, recovery, challenge and test flow is implemented.
- Do not display MFA as enabled until enforced server-side.

### P6 — Server Management
- Integrate existing health dashboard and diagnostics.
- Display unknown when a service has no authoritative health signal.
- Keep API and License service protocols distinct; never infer License API TLS/health.
- Keep hostnames and LAN-only networking behaviour.

### P7 — Backup & Recovery
- Inventory database, entitlement, license identity, TLS identity, Vault metadata and Library storage dependencies first.
- Add verified backup manifests, checksums, retention controls and restore preview.
- Restore must be explicit, staged, validated and recoverable.
- Never overwrite active data or identity silently.
- No automatic backup/restore until recovery tests exist.

### P8 — Hardening and scale validation
- Responsive layout, accessibility, pagination and bounded polling.
- Backend authorization tests for every privileged endpoint.
- Migration compatibility tests against a copy of a populated legacy database.
- Concurrent session, audit, ACL and LAN load tests at 50+ clients.
- Windows runtime validation for Server and Client installers.

## 4. API and data rules

- Reuse existing endpoints where their semantics are sufficient.
- Add narrowly scoped server endpoints only when UI requirements cannot be met safely.
- Every new privileged endpoint must authenticate, authorize with the existing permission system, validate input, audit the outcome, and return redacted data.
- Use additive migrations only; migration must be idempotent and tested against a populated database copy.
- UI must handle 401, 403, offline, timeout, unknown and partial-service states explicitly.

## 5. Phase gates

A phase is complete only when:
1. Its code and tests are committed.
2. Existing relevant tests pass.
3. New regression tests pass.
4. Preservation checks confirm no destructive changes to identity/data contracts.
5. Windows CI is green.
6. Runtime checks are documented; untested behaviour remains labelled pending.

## 6. Initial repository audit findings

The current `CentralAdminPanel.tsx` is a single long modal containing account management, role permissions, Vault ACL, folder management and the latest 200 audit events. It currently loads users, audit, roles and ACL in parallel. Audit is capped at 200 records in the UI. The backend exposes a server-authoritative ACL evaluator (`CheckVaultAccess`) and a redacted health summary, but no UI-safe effective-access preview or session inventory endpoint was confirmed in the initial audit.

The existing auth implementation uses Argon2id password hashes, opaque bearer sessions stored as hashes, 12-hour sessions, and 12–256 character password validation. These contracts are preserved.

## 7. Explicit non-goals

- No database reset or replacement.
- No account/password/role/permission ID rewrite.
- No ACL reset or reinterpretation.
- No TLS certificate/key regeneration.
- No licensing or activation migration.
- No public internet, VPN, cloud relay or remote exposure.
- No claim of MFA, backup restore, or 50+ client readiness until implemented and tested.

## 8. Implementation progress — 2026-12-26

### P3 — Audit Center (implementation committed; verification pending)

- Added bounded server-side pagination (default 50, maximum 100, offset capped at 100,000).
- Added username, action, HTTP result-code and UTC date-range filters.
- Added filtered CSV export with a 5,000-row ceiling and spreadsheet-formula prefix neutralization.
- Added an audit_export event for each successful export.
- Kept audit reads and exports behind the existing Super Admin-only administration gate.
- Added regression tests for pagination, filters, date validation, authorization, export auditing and CSV formula injection.
- Added UI controls for date filters, page navigation and filtered CSV export.
- CI exposed an existing bootstrap regression: automatically generated wildcard Allow ACL rows contradicted the default-deny evaluator. The bootstrap no longer synthesizes those grants, and a regression test now protects the default-deny contract. Existing ACL rows are not deleted or rewritten.
- No schema migration, audit-history edit/delete API, identity change, TLS change or licensing change.

Gate: The available CI run failed on the older commit because of the wildcard ACL regression. The correction is committed, but the latest commit still needs Go tests, frontend tests/type-check, Windows CI and runtime verification. P3 is not declared complete until those gates pass.

### P4 — Active Sessions (backend and UI implementation committed; verification pending)

- Added a Super Admin-only active-session inventory with bounded pagination (default 100, maximum 500).
- Returns only session row ID, user ID, username, role, created/expiry timestamps and a current-session marker.
- Never returns bearer tokens, token hashes or derived token fingerprints. Client IP is not shown because the existing session schema does not store it.
- Added targeted session revocation and revoke-all for a selected user; both operations are audited.
- Reuses the existing session table, token-hash authentication, expiry rules and revocation semantics. No schema migration or session lifetime change.
- Added UI inventory, refresh, targeted revoke and revoke-all confirmation actions. The current Super Admin session cannot be revoked from its individual row; revoke-all warns that it may require signing in again.

Gate: Go tests, frontend tests/type-check, Windows CI and runtime checks remain pending. P4 is not declared complete until those gates pass.

### P5 — Security Center (implementation committed; verification pending)

- Added a Super Admin-only, read-only security summary derived from persisted audit events over a rolling 24-hour window.
- Reports login failures, access denials and privileged administrative actions, plus the latest security-relevant events.
- Displays existing password length, session lifetime and login-throttle policy values.
- Explicitly labels login-throttle state as memory-only and MFA as not implemented/not enforced. No MFA capability is claimed.
- No new telemetry schema, lockout persistence, MFA enrollment/challenge flow, authentication change or license change.

Gate: Go tests, frontend tests/type-check, Windows CI and runtime checks remain pending. P5 is not declared complete until those gates pass.

### P6 — Server Management (read-only implementation committed; verification pending)

- Added a Super Admin-only server summary using the existing Central health queries, setup state and locally stored product entitlement.
- Integrated the existing `/api/admin/network/health` dashboard for runtime, scanner, service and client telemetry.
- Displays Central API/database availability only when the authenticated summary request and its database queries succeed.
- Displays entitlement plan, expiry and normalized feature list without exposing license IDs, device fingerprints, keys or tokens.
- License API, TLS identity and network-binding probes remain unknown unless an authoritative service probe reports otherwise.
- No service restart, host/network reconfiguration, certificate operation or License API protocol change is introduced.

Gate: Go tests, frontend tests/type-check, Windows CI and runtime checks remain pending. P6 is not declared complete until those gates pass.

### P7 — Backup & Recovery (Central archive preview committed; cross-service recovery incomplete)

- Audited the existing Central backup/restore scripts and documented their scope in the administration UI.
- Added a read-only backup verifier that validates ZIP paths, manifest version, duplicate/path-traversal entries, file count, expanded size, file lengths and SHA-256 hashes before restore confirmation.
- Restore UI now displays a preview with archive date, file/database/Vault counts, required `central-auth.db` presence, Central TLS pair presence and bootstrap-token presence. The verifier blocks preview when the Central auth database is absent. The existing restore operation still performs its own validation, retains the prior Central data directory and attempts health-checked rollback.
- Added a separate encrypted License Server backup for `dtit-licenses.db` (including present SQLite sidecars), the Ed25519 signing pair, and the License TLS certificate/private key. The service is stopped and verified before copying; a running-but-unhealthy process causes a fail-closed abort.
- The License archive uses AES-256-CBC + HMAC-SHA256 with PBKDF2-SHA256 (250,000 iterations), a user-supplied passphrase, and round-trip authentication/hash/key-pair verification. The archive file ACL is restricted to the current operator and local Administrators.
- Added a read-only verifier and UI actions to create and verify the encrypted License Server backup, plus a fresh-server-only restore path. Restore authenticates the archive, checks the manifest and hashes, verifies the Ed25519 key pair, stages files, applies private-key ACLs, refuses existing identity/data and requires successful HTTPS health after startup. The separate signing-key-only backup remains available.
- Central and License backups are separate operator steps, not a single atomic snapshot. The Central archive does not include the separate `%ProgramData%\DTIT\License` data.
- Added `Test-DTIT-Coordinated-Recovery.ps1`: verifies both archives before any restore, prompts for the License passphrase without storing it, records both archive SHA-256 hashes, manifest timestamps, required data/identity presence and timestamp skew in an ACL-restricted recovery plan. It performs no live service or data mutation.
- The coordinated preflight explicitly labels recovery as sequential/non-atomic. A timestamp window under 15 minutes is not represented as proof of a transactionally consistent snapshot.
- Added a detailed isolated Windows Server/PC restore-rehearsal runbook covering preconditions, paired backup preflight, sequential restore, identity/ACL/Vault/signing/TLS validation, disposable-host snapshot rollback, evidence retention and repeat-success acceptance. This remains an operator-run gate; CI cannot attest to a physical restore.
- Added `Invoke-DTIT-Backup-Retention.ps1` for separate Central and encrypted License archive sets. It verifies every matching archive before pruning, retains the newest configured count, enforces a minimum age, defaults to dry-run, requires `-Apply` plus exact interactive confirmation, and aborts all deletion if any archive fails verification. License archive verification prompts separately for each passphrase; credentials are not stored.
- Added a Central Administration accessibility hardening pass: dialog focus is moved into the modal, Tab/Shift+Tab are trapped, Escape closes the dialog, focus returns to the opener, form controls receive accessible names, error messages are announced, navigation exposes the current section, reduced-motion preferences are respected, and visible/forced-colour keyboard focus styles are provided.
- Added Vitest accessibility contract checks for these static UI guarantees. These are regression checks, not a substitute for manual keyboard/screen-reader testing or a full WCAG audit.
- The archive is ACL-restricted but not encrypted. The UI warns operators to keep it on a separate protected disk and not to share it publicly.
- Added the backup verifier to the Windows PowerShell syntax-validation list.
- No browser-triggered restore or automatic backup is introduced. Existing License identity/data is never overwritten; the restore path is restricted to an uninitialized License Server data root.

Gate: A coordinated restore workflow that validates and restores both Central and License Server datasets, retention policy, a real restore rehearsal, populated-data recovery validation, Go/frontend tests, Windows CI and runtime checks remain pending. P7 is not declared complete until those gates pass.

### P8 — Hardening and scale validation (partial implementation committed; verification pending)

- Added 100-row Active Sessions UI pagination, refresh controls and accessible current-section navigation state.
- Added a 50-concurrent-operation backend regression test exercising session inventory, security summary and default-deny ACL evaluation.
- Added a populated-database reopen compatibility test proving existing user identity, session, entitlement and explicit ACL rows survive reopening without schema replacement.
- Existing audit pagination remains bounded at 50 rows per page; session API/UI pagination is bounded at 100 rows per page and 500 rows per API request.
- Administration refresh remains operator-triggered; no unbounded background polling was added.
- Optional Security Center, Server Management and Network Health panels degrade independently; their failure no longer blocks core user/role/ACL/session administration.
- Added `Test-DTIT-Central-LAN-Concurrency.ps1`, a read-only HTTPS harness for 50 simulated concurrent workers from one LAN workstation. It authenticates once, keeps the bearer token in memory, exercises bounded Super Admin GET telemetry endpoints, prints latency/error summaries, and requires explicit target confirmation. It does not disable TLS validation or mutate server data.
- Extended the LAN harness to export redacted per-physical-PC JSON evidence when run with `-Concurrency 1` and `-EvidencePath`. Added `Measure-DTIT-Central-LAN-Distributed-Evidence.ps1`, which requires 50 distinct client IDs and physical machine names, rejects duplicate/mixed-target evidence, checks request counters and computes aggregate failure rate and latency percentiles.
- Hardened the distributed evidence aggregator to validate per-request HTTP status/latency data against declared counters, recompute each client's failure percentage, require parseable UTC timestamps and enforce a configurable maximum evidence window (default two hours). Added a PowerShell functional regression suite covering valid aggregation, duplicate physical machines, mixed targets, inconsistent counters and out-of-window evidence; wired it into Windows CI.
- Added a distributed 50+ PC execution runbook, evidence collection and server-side CPU/memory/network/error-log requirements. The harness and aggregator prepare and verify evidence; they do not remotely execute clients or constitute an actual completed load test.
- A true 50+ simultaneous LAN-client load test, populated legacy database migration/recovery test, full accessibility audit, race-enabled Go run, Windows runtime validation and complete CI pass remain pending.
- The single-workstation concurrency harness is a rehearsal aid only; it does not satisfy the required 50+ separate physical LAN-client acceptance test. Distributed client runs and server resource monitoring remain mandatory.

Gate: P8 is not complete until all phase gates and scale/runtime checks pass.

