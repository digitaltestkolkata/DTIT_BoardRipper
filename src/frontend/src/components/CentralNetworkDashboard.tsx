import { useCallback, useEffect, useRef, useState } from 'react';

type NetworkSnapshot = {
  collectedAt: string;
  hostname: string;
  adapters: Array<{ name: string; mac?: string; up: boolean; ipv4: string[] }>;
  neighbors: Array<{ ip: string; mac?: string; interface?: string; state?: string; source: string }>;
  limitations: string[];
};

type HealthSnapshot = {
  generated_at: string;
  overall_status: 'healthy' | 'degraded' | 'critical' | string;
  uptime_seconds: number;
  build_version: string;
  runtime: { go_version: string; goroutines: number; heap_alloc_bytes: number; heap_sys_bytes: number; gc_count: number; last_gc_unix_nano: number };
  services: Record<string, { status: string; detail?: string }>;
  scanner: { state: string; last_scan: { running: boolean; total: number; scanned: number; errors: number; completed_at: number } };
  clients: { active_sessions: number; recent_authenticated_activity: number; recent_auth_failures: number; window_minutes: number; recent_events: Array<{ occurred_at: string; action: string; result_code: number }> };
};

const overlay: React.CSSProperties = { position: 'fixed', inset: 0, zIndex: 22000, display: 'grid', placeItems: 'center', padding: 18, background: '#020617bb', color: '#f8fafc' };
const card: React.CSSProperties = { width: 'min(100%, 1050px)', maxHeight: '90vh', overflow: 'auto', padding: 22, borderRadius: 14, background: '#0f172a', border: '1px solid #475569', display: 'grid', gap: 15, boxShadow: '0 24px 90px #0009' };
const tile: React.CSSProperties = { padding: 13, border: '1px solid #334155', borderRadius: 9, background: '#111c30', display: 'grid', gap: 5, minWidth: 0 };

function bytes(value: number) {
  if (!Number.isFinite(value) || value < 0) return '—';
  if (value < 1024 * 1024) return (value / 1024).toFixed(1) + ' KB';
  return (value / (1024 * 1024)).toFixed(1) + ' MB';
}
function duration(seconds: number) {
  const s = Math.max(0, Math.floor(seconds || 0));
  const d = Math.floor(s / 86400), h = Math.floor((s % 86400) / 3600), m = Math.floor((s % 3600) / 60);
  return d + 'd ' + h + 'h ' + m + 'm';
}
function State({ value }: { value: string }) {
  const color = value === 'healthy' ? '#86efac' : value === 'disabled' || value === 'unknown' ? '#fcd34d' : '#fca5a5';
  return <strong style={{ color, textTransform: 'uppercase', fontSize: 11 }}>{value}</strong>;
}

export function CentralNetworkDashboard() {
  const [open, setOpen] = useState(false);
  const [snapshot, setSnapshot] = useState<HealthSnapshot | null>(null);
  const [network, setNetwork] = useState<NetworkSnapshot | null>(null);
  const [networkError, setNetworkError] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [stale, setStale] = useState(false);
  const inFlight = useRef(false);
  const mounted = useRef(true);
  const snapshotRef = useRef<HealthSnapshot | null>(null);

  const refresh = useCallback(async () => {
    if (inFlight.current) return;
    inFlight.current = true;
    setBusy(true);
    try {
      const [response, networkResponse] = await Promise.all([
        fetch('/api/admin/network/health', { cache: 'no-store' }),
        fetch('/api/admin/network/discovery', { cache: 'no-store' }),
      ]);
      if (!response.ok) throw new Error(response.status === 403 ? 'Super Admin access is required.' : 'Health snapshot unavailable (HTTP ' + response.status + ').');
      const next = await response.json() as HealthSnapshot;
      if (mounted.current) { snapshotRef.current = next; setSnapshot(next); setError(''); setStale(false); }
      if (networkResponse.ok) {
        const inventory = await networkResponse.json() as NetworkSnapshot;
        if (mounted.current) { setNetwork(inventory); setNetworkError(''); }
      } else if (mounted.current) {
        setNetworkError('LAN inventory unavailable (HTTP ' + networkResponse.status + ').');
      }
    } catch (e) {
      if (mounted.current) { setError(e instanceof Error ? e.message : 'Health refresh failed.'); setStale(Boolean(snapshotRef.current)); }
    } finally {
      inFlight.current = false;
      if (mounted.current) setBusy(false);
    }
  }, []);

  useEffect(() => { mounted.current = true; return () => { mounted.current = false; }; }, []);
  useEffect(() => {
    if (!open) return;
    void refresh();
    const id = window.setInterval(() => { void refresh(); }, 15000);
    return () => window.clearInterval(id);
  }, [open, refresh]);

  function exportSnapshot() {
    if (!snapshot) return;
    const blob = new Blob([JSON.stringify(snapshot, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = 'dtit-central-health-' + new Date().toISOString().replace(/[:.]/g, '-') + '.json';
    anchor.click();
    window.setTimeout(() => URL.revokeObjectURL(url), 1000);
  }

  return <>
    <button type="button" onClick={() => setOpen(true)} style={{ border: '1px solid #2563eb', borderRadius: 6, padding: '6px 10px', cursor: 'pointer', background: '#172554', color: '#dbeafe' }}>Network Dashboard</button>
    {open && <div role="presentation" onMouseDown={e => { if (e.target === e.currentTarget) setOpen(false); }} style={overlay}>
      <section role="dialog" aria-modal="true" aria-labelledby="central-network-title" style={card}>
        <header style={{ display: 'flex', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
          <div style={{ flex: 1 }}>
            <div style={{ color: '#60a5fa', fontSize: 10, fontWeight: 800, letterSpacing: 1.5 }}>SUPER ADMIN · CENTRAL LAN</div>
            <h2 id="central-network-title" style={{ margin: '4px 0' }}>Central Server Network Dashboard</h2>
            <div style={{ color: '#94a3b8', fontSize: 11 }}>Read-only monitoring · refresh every 15 seconds while open</div>
          </div>
          <button type="button" disabled={busy} onClick={() => void refresh()}>{busy ? 'Refreshing…' : 'Refresh now'}</button>
          <button type="button" onClick={() => setOpen(false)}>Close</button>
        </header>
        {error && <div role="alert" style={{ color: '#fca5a5', background: '#7f1d1d33', borderRadius: 7, padding: 10, fontSize: 12 }}>{error}{stale ? ' Showing the last successful snapshot.' : ''}</div>}
        {snapshot && <>
          <div style={{ display: 'flex', alignItems: 'center', gap: 10, flexWrap: 'wrap' }}>
            <State value={snapshot.overall_status} />
            <span style={{ color: '#94a3b8', fontSize: 11 }}>Last updated: {new Date(snapshot.generated_at).toLocaleString()}{stale ? ' · STALE' : ''}</span>
            <span style={{ color: '#94a3b8', fontSize: 11 }}>Build: {snapshot.build_version}</span>
          </div>
          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(150px,1fr))', gap: 9 }}>
            <div style={tile}><span style={{ color: '#94a3b8', fontSize: 11 }}>Server uptime</span><strong>{duration(snapshot.uptime_seconds)}</strong></div>
            <div style={tile}><span style={{ color: '#94a3b8', fontSize: 11 }}>Active sessions</span><strong>{snapshot.clients.active_sessions}</strong><span style={{ color: '#64748b', fontSize: 10 }}>Not unique physical PCs</span></div>
            <div style={tile}><span style={{ color: '#94a3b8', fontSize: 11 }}>Go goroutines</span><strong>{snapshot.runtime.goroutines}</strong></div>
            <div style={tile}><span style={{ color: '#94a3b8', fontSize: 11 }}>Heap allocated</span><strong>{bytes(snapshot.runtime.heap_alloc_bytes)}</strong></div>
            <div style={tile}><span style={{ color: '#94a3b8', fontSize: 11 }}>Recent sign-ins</span><strong>{snapshot.clients.recent_authenticated_activity}</strong><span style={{ color: '#64748b', fontSize: 10 }}>Last {snapshot.clients.window_minutes} minutes</span></div>
            <div style={tile}><span style={{ color: '#94a3b8', fontSize: 11 }}>Authentication failures</span><strong>{snapshot.clients.recent_auth_failures}</strong></div>
          </div>
          <section style={{ display: 'grid', gap: 8 }}>
            <h3 style={{ margin: 0, fontSize: 14 }}>Service health</h3>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(230px,1fr))', gap: 8 }}>
              {Object.entries(snapshot.services).map(([name, service]) => <div key={name} style={tile}>
                <div style={{ display: 'flex', justifyContent: 'space-between', gap: 8 }}><strong style={{ textTransform: 'capitalize', fontSize: 12 }}>{name.replaceAll('_', ' ')}</strong><State value={service.status} /></div>
                {service.detail && <span style={{ color: '#94a3b8', fontSize: 11 }}>{service.detail}</span>}
              </div>)}
            </div>
          </section>
          <section style={{ display: 'grid', gap: 7 }}>
            <h3 style={{ margin: 0, fontSize: 14 }}>Scanner status</h3>
            <div style={{ color: '#cbd5e1', fontSize: 12 }}>State: {snapshot.scanner.state} · Scanned: {snapshot.scanner.last_scan.scanned}/{snapshot.scanner.last_scan.total} · Errors: {snapshot.scanner.last_scan.errors}</div>
          </section>
          <section style={{ display: 'grid', gap: 8 }}>
            <h3 style={{ margin: 0, fontSize: 14 }}>LAN adapter inventory</h3>
            {networkError && <div role="alert" style={{ color: '#fca5a5', fontSize: 11 }}>{networkError}</div>}
            {network && <>
              <div style={{ color: '#94a3b8', fontSize: 11 }}>Server hostname: {network.hostname || 'Unavailable'} · Collected: {new Date(network.collectedAt).toLocaleString()}</div>
              <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit,minmax(230px,1fr))', gap: 8 }}>
                {network.adapters.map((adapter, i) => <div key={adapter.name + i} style={tile}>
                  <strong style={{ fontSize: 12 }}>{adapter.name} · {adapter.up ? 'UP' : 'DOWN'}</strong>
                  <span style={{ fontSize: 11, color: '#cbd5e1' }}>IPv4: {adapter.ipv4.join(', ') || 'Unavailable'}</span>
                  <span style={{ fontSize: 11, color: '#94a3b8' }}>MAC: {adapter.mac || 'Unavailable'}</span>
                </div>)}
              </div>
              <h4 style={{ margin: '5px 0 0', fontSize: 12 }}>Known LAN neighbors ({network.neighbors.length})</h4>
              {network.neighbors.length ? <div style={{ overflowX: 'auto' }}>
                <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 11 }}>
                  <thead><tr>{['IP address', 'MAC address', 'Interface', 'State', 'Source'].map(label => <th key={label} style={{ textAlign: 'left', padding: 7, borderBottom: '1px solid #334155', color: '#94a3b8' }}>{label}</th>)}</tr></thead>
                  <tbody>{network.neighbors.map((neighbor, i) => <tr key={neighbor.ip + i}>
                    <td style={{ padding: 7, borderBottom: '1px solid #1e293b' }}>{neighbor.ip}</td>
                    <td style={{ padding: 7, borderBottom: '1px solid #1e293b' }}>{neighbor.mac || 'Unavailable'}</td>
                    <td style={{ padding: 7, borderBottom: '1px solid #1e293b' }}>{neighbor.interface || '—'}</td>
                    <td style={{ padding: 7, borderBottom: '1px solid #1e293b' }}>{neighbor.state || '—'}</td>
                    <td style={{ padding: 7, borderBottom: '1px solid #1e293b' }}>{neighbor.source}</td>
                  </tr>)}</tbody>
                </table>
              </div> : <div style={{ color: '#94a3b8', fontSize: 11 }}>No cached LAN neighbors found. This does not prove the LAN is empty.</div>}
              <ul style={{ margin: 0, paddingLeft: 18, color: '#94a3b8', fontSize: 10 }}>
                {network.limitations.map((limitation, i) => <li key={i}>{limitation}</li>)}
              </ul>
            </>}
          </section>
          <section style={{ display: 'grid', gap: 7 }}>
            <h3 style={{ margin: 0, fontSize: 14 }}>Recent activity</h3>
            {snapshot.clients.recent_events.length ? snapshot.clients.recent_events.map((event, i) => <div key={i} style={{ display: 'flex', justifyContent: 'space-between', gap: 10, borderTop: '1px solid #334155', padding: '7px 0', fontSize: 11 }}>
              <span>{event.action.replaceAll('_', ' ')}</span><span style={{ color: '#94a3b8' }}>{new Date(event.occurred_at).toLocaleString()} · HTTP {event.result_code}</span>
            </div>) : <span style={{ color: '#94a3b8', fontSize: 11 }}>No recent events in this window.</span>}
          </section>
          <div style={{ display: 'flex', justifyContent: 'flex-end' }}><button type="button" onClick={exportSnapshot}>Export redacted JSON</button></div>
        </>}
        {!snapshot && busy && <div role="status" style={{ color: '#93c5fd', fontSize: 12 }}>Loading server health snapshot…</div>}
      </section>
    </div>}
  </>;
}
