# LAN-6 — Central Server Health Monitoring + Admin Network Dashboard

Status: specification / implementation gate  
Target branch: `feature/dtit-lan6-health-dashboard`  
Base: `feature/dtit-lan-only-50plus`  
Deployment: LAN-only, Wi-Fi + Ethernet, 50+ Client PCs

## 1. Goals

Provide the Super Admin with a read-only operational view of the Central Server and its LAN clients. Monitoring must be useful for diagnosis without changing application state or weakening security.

LAN-6 does not introduce remote access, public endpoints, cloud telemetry, router configuration, VPN, port forwarding, or public relay services.

## 2. Access control

- Dashboard API must be registered only in Central Server mode.
- Every dashboard request requires an authenticated Central session.
- Handler must explicitly require `RoleSuperAdmin`; do not rely only on a hidden frontend button.
- Regular Admin and User roles receive HTTP 403.
- Every successful or rejected dashboard access should be recorded through the existing Central audit store, without recording credentials or bearer tokens.
- Responses use `Cache-Control: no-store, private`.
- Do not add a broad permission to regular-user default roles.

## 3. Monitoring model

### 3.1 Process / host snapshot

Read-only fields:
- Server process uptime and start timestamp.
- Application version/build identifier when available.
- Go runtime version, goroutine count, heap allocation, heap system bytes, GC count and last GC time.
- Process health state and snapshot timestamp.

Do not report OS-level CPU, disk SMART, or host-wide memory unless a supported Windows implementation is added and tested. Runtime heap is not equivalent to total process working set.

### 3.2 Service checks

| Component | Check | Status semantics |
|---|---|---|
| Central API | In-process readiness | healthy while listener is serving |
| License API | Bounded HTTPS/TCP probe to configured local service | healthy / degraded / unavailable / unknown |
| Databank | Bounded read-only DB ping or minimal read transaction | healthy / degraded / unavailable |
| PDF index | DB availability when configured | healthy / disabled / unavailable |
| Library | Scan-root exists and is a directory; scanner state | healthy / missing / inaccessible / scanning |
| mDNS | Discovery advertiser lifecycle state | running / stopped / unknown |

Important:
- Do not claim the License API is TLS unless the deployed License Server protocol has been confirmed. Protocol must be configured/verified before interpreting the TLS probe.
- Do not expose filesystem paths in the response. Return only safe state and a short operator-facing reason.
- A missing optional PDF index is `disabled`, not a whole-server failure.
- Library inaccessible is a degraded component, not a reason to move or recreate data.

### 3.3 LAN client / session summary

Use existing Central session storage and audit events. Aggregate only:
- Active, non-revoked, non-expired session count.
- Distinct active session count (not claimed as unique physical PCs).
- Recent successful authenticated activity count in a bounded time window.
- Recent failed authentication / connection audit counts.
- Recent activity buckets for a short fixed window.

Do not expose session tokens, token hashes, passwords, raw request headers, or full client fingerprints. Source IP display should be masked or omitted by default; raw IP access is not required for LAN-6.

A session count is not the same as concurrent TCP connections or unique installed clients. Label it accurately.

## 4. API contract

Suggested endpoint: `GET /api/admin/network/health`

- Central mode only.
- Super Admin only.
- Read-only, no request body.
- Bounded DB queries and bounded network probes; no unbounded external waits.
- Response includes `generated_at`, `uptime_seconds`, `runtime`, `services`, `clients`, and `recent_events`.
- Do not return internal paths, environment variables, secrets, certificate private material, license keys, user passwords, or session identifiers.
- Use a short cache-control policy of `no-store`; the UI polls at a conservative interval (default 15 seconds), with manual refresh.
- Return partial component status when one optional subsystem is unavailable; do not fail the entire snapshot for an optional service.

Example response shape (illustrative; values are not production measurements):

```json
{
  "generated_at": "RFC3339 timestamp",
  "uptime_seconds": 12345,
  "runtime": {
    "go_version": "go version",
    "goroutines": 42,
    "heap_alloc_bytes": 12345678,
    "heap_sys_bytes": 23456789,
    "gc_count": 12
  },
  "services": {
    "central_api": {"status": "healthy"},
    "license_api": {"status": "unknown", "detail": "protocol not verified"},
    "databank": {"status": "healthy"},
    "pdf_index": {"status": "disabled"},
    "library": {"status": "inaccessible"},
    "mdns": {"status": "unknown"}
  },
  "clients": {
    "active_sessions": 0,
    "recent_authenticated_activity": 0,
    "recent_auth_failures": 0,
    "window_minutes": 15
  },
  "recent_events": []
}
```

## 5. Admin dashboard UI

Add a dedicated Network Dashboard entry inside the existing Super Admin Administration area.

Sections:
1. Overall status summary: Healthy / Degraded / Critical.
2. Server runtime cards: uptime, goroutines, heap allocation, GC count.
3. Service health table with state, last check time, and safe detail.
4. Client activity summary: active sessions and recent activity/failure counts.
5. Recent operational events with timestamp, category, result; no secret-bearing event payloads.
6. Refresh timestamp, manual refresh, conservative auto-refresh, and JSON export.

UI rules:
- Only render the entry for `super_admin`.
- The backend must still enforce the role.
- Poll only while the dashboard is open; stop polling on close/unmount.
- Prevent overlapping requests and show stale-data state if a refresh fails.
- Do not show raw IPs, paths, tokens, certificate private material, or database filenames.
- Export only the same redacted snapshot shown in the UI.

## 6. Performance and resilience

- No per-client continuous socket tracking in LAN-6.
- No high-frequency polling; default 15 seconds while dashboard is open.
- DB checks must have explicit short timeouts.
- Health collection must not run expensive scans, VACUUM, migrations, or file hashing.
- Do not enumerate the Library recursively during a health request.
- Use bounded audit queries and aggregate in SQL where possible.
- Optional component failures must not crash the server or block the health endpoint.
- Do not persist high-frequency metric history to the existing databank or auth DB. Initial history is in-memory and bounded; persistence requires a separate reviewed design.

## 7. Data safety / compatibility invariants

LAN-6 must not:
- Create, reset, migrate, compact, or delete existing databases as a side effect of monitoring.
- Change Library root, move Library files, or trigger scans.
- Change TLS certificate/key, license signing keys, license DB, or account/session records.
- Change role permissions or login/session semantics.
- Change TCP 8787, TCP 8788, UDP 5353, or firewall scope.
- Add public network access or local-mode fallback.
- Change existing BoardView/PDF workflows.

## 8. Acceptance tests

### Backend
- Super Admin receives 200 and a redacted health snapshot.
- Admin/User receive 403.
- Unauthenticated request receives 401.
- Endpoint is unavailable outside Central mode.
- Response includes generated timestamp and non-negative uptime/runtime counters.
- Optional PDF index disabled state does not mark the whole server critical.
- Inaccessible Library is reported as degraded without moving or deleting anything.
- DB timeout produces bounded degraded status, not a hung request.
- Export/API response contains no tokens, token hashes, passwords, private keys, environment variables, raw DB paths, or session identifiers.
- Health requests do not write to the databank or create sessions.

### Frontend
- Dashboard entry appears only for Super Admin.
- Polling starts only while open and stops on close/unmount.
- Overlapping requests are prevented.
- Failed refresh preserves last good snapshot and marks it stale.
- JSON export matches the redacted UI payload.

### Windows / LAN
- Windows Server and Client build.
- Validate against one wired and one Wi-Fi client.
- Confirm existing login, RBAC, licensing, TLS hostname validation, discovery and reconnect remain unchanged.
- Verify 8787/8788/5353 firewall rules remain LocalSubnet-scoped.
- Run 50+ client load test before production rollout.

## 9. Known dependencies / implementation gates

- Confirm the actual License Server protocol on port 8788 before enabling its health status as a pass/fail signal.
- Confirm the available Central auth-store query methods for active-session and audit aggregation; do not expose raw tables or add unsafe SQL from the HTTP handler.
- Confirm databank and PDF index expose safe read-only health methods. If not, add narrowly scoped ping methods with explicit contexts/timeouts.
- mDNS advertiser currently runs as a goroutine; add an explicit lifecycle signal only if it can be done without changing discovery behavior.
- Do not mark LAN-6 production-ready until Windows build/runtime, RBAC negative tests, secret-redaction tests, and LAN validation pass.
