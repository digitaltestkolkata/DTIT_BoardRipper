import { useState } from 'react';

function Result({ ok, text }: { ok: boolean; text: string }) {
  return <span style={{ color: ok ? '#86efac' : '#fca5a5', fontWeight: 700 }}>{ok ? 'PASS' : 'CHECK'} · {text}</span>;
}

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return <section style={{ display: 'grid', gap: 7, padding: '10px 0', borderTop: '1px solid #334155' }}>
    <strong style={{ fontSize: 13 }}>{title}</strong>{children}
  </section>;
}

export function CentralDiagnosticsPanel() {
  const api = window.electronAPI?.central;
  const [open, setOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [report, setReport] = useState<Awaited<ReturnType<NonNullable<typeof api>['runDiagnostics']>> | null>(null);
  const [error, setError] = useState('');
  const [appChecks, setAppChecks] = useState<Array<{ label: string; ok: boolean; detail: string }>>([]);

  if (!window.electronAPI?.centralClientMode || !api?.runDiagnostics) return null;

  async function run() {
    setBusy(true); setError('');
    try {
      const nativeReport = await api!.runDiagnostics();
      setReport(nativeReport);
      // The CentralAuthGate injects the existing Central session token into
      // same-origin API calls. These are read-only checks; no file is modified.
      const checks: Array<{ label: string; ok: boolean; detail: string }> = [];
      const meResponse = await fetch('/api/central/me', { cache: 'no-store' });
      checks.push({
        label: 'Central account authentication',
        ok: meResponse.ok,
        detail: meResponse.ok ? 'Authenticated Central session accepted.' : 'HTTP ' + meResponse.status + (meResponse.status === 401 ? ' · Sign in again.' : ''),
      });
      if (meResponse.ok) {
        const statsResponse = await fetch('/api/databank/stats', { cache: 'no-store' });
        checks.push({
          label: 'Library metadata permission',
          ok: statsResponse.ok,
          detail: statsResponse.ok ? 'Read-only Library statistics endpoint is accessible.' : 'HTTP ' + statsResponse.status + (statsResponse.status === 403 ? ' · Current account has no read permission.' : ''),
        });
      } else {
        checks.push({ label: 'Library metadata permission', ok: false, detail: 'Skipped because Central authentication did not pass.' });
      }
      setAppChecks(checks);
    }
    catch (e) { setError(e instanceof Error ? e.message : 'Diagnostics failed.'); }
    finally { setBusy(false); }
  }

  function exportReport() {
    if (!report) return;
    const blob = new Blob([JSON.stringify(report, null, 2)], { type: 'application/json' });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement('a');
    anchor.href = url;
    anchor.download = `dtit-lan-diagnostics-${new Date().toISOString().replace(/[:.]/g, '-')}.json`;
    anchor.click();
    URL.revokeObjectURL(url);
  }

  return <>
    <button type="button" onClick={() => { setOpen(true); void run(); }}
      style={{ position: 'fixed', zIndex: 9001, right: 14, bottom: 12, padding: '6px 10px', borderRadius: 7, border: '1px solid #475569', color: '#e2e8f0', background: '#111827ed', fontSize: 11, cursor: 'pointer' }}>
      Connection Diagnostics
    </button>
    {open && <div role="presentation" onMouseDown={e => { if (e.target === e.currentTarget) setOpen(false); }}
      style={{ position: 'fixed', inset: 0, zIndex: 21000, display: 'grid', placeItems: 'center', padding: 16, background: '#020617bb' }}>
      <section role="dialog" aria-modal="true" aria-labelledby="lan-diagnostics-title"
        style={{ width: 'min(100%, 760px)', maxHeight: '88vh', overflow: 'auto', padding: 20, borderRadius: 14, color: '#f8fafc', background: '#0f172a', border: '1px solid #475569', boxShadow: '0 20px 80px #0009', display: 'grid', gap: 10 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 12 }}>
          <div style={{ flex: 1 }}>
            <h2 id="lan-diagnostics-title" style={{ margin: 0, fontSize: 20 }}>LAN Connection Diagnostics</h2>
            <div style={{ marginTop: 4, fontSize: 11, opacity: .7 }}>Read-only checks · configured hostname · TCP 8787/8788 · TLS validation · mDNS</div>
          </div>
          <button type="button" onClick={() => void run()} disabled={busy} style={{ padding: '8px 12px' }}>{busy ? 'Checking…' : 'Run again'}</button>
          <button type="button" onClick={() => setOpen(false)} aria-label="Close diagnostics">✕</button>
        </div>
        {busy && <div role="status" style={{ color: '#93c5fd' }}>Running DNS, TCP, TLS and mDNS checks. This may take a few seconds…</div>}
        {error && <div role="alert" style={{ color: '#fca5a5' }}>{error}</div>}
        {report && <>
          <div style={{ fontSize: 11, opacity: .7 }}>Generated: {new Date(report.generatedAt).toLocaleString()} · Server: {report.hostname || 'Not configured'}</div>
          {report.error && <div role="alert" style={{ color: '#fca5a5' }}>{report.error}</div>}
          <Section title="1. Central account and Library permission">
            {appChecks.length ? appChecks.map((check, i) => <div key={i} style={{ fontSize: 12 }}><Result ok={check.ok} text={check.label + ' · ' + check.detail} /></div>) : <div style={{ fontSize: 12, opacity: .7 }}>Application permission checks have not run yet.</div>}
            <div style={{ fontSize: 11, opacity: .7 }}>File-opening is verified by opening a permitted BoardView, Schematic, BIOS or Image from the Library; this diagnostic does not download or expose file contents.</div>
          </Section>
          <Section title="2. Network adapters">
            {report.adapters.length ? report.adapters.map((a, i) => <div key={i} style={{ fontSize: 12 }}>{a.name} · IPv{a.family === 'IPv6' || a.family === 6 ? '6' : '4'} · {a.address}</div>) : <div style={{ fontSize: 12, opacity: .7 }}>No active non-loopback adapters reported.</div>}
          </Section>
          <Section title="3. DNS hostname resolution">
            {report.dns.map((d, i) => <div key={i} style={{ fontSize: 12 }}><Result ok={Boolean(d.address)} text={d.address ? `${d.address} (IPv${d.family})` : d.error || 'No DNS result'} /></div>)}
          </Section>
          <Section title="4. TCP reachability">
            {report.tcp.map(item => <div key={item.port} style={{ fontSize: 12, display: 'flex', justifyContent: 'space-between', gap: 8 }}><span>TCP {item.port} · {item.durationMs} ms</span><Result ok={item.ok} text={item.message} /></div>)}
          </Section>
          <Section title="5. TLS certificate validation">
            {report.tls.map(item => <div key={item.port} style={{ display: 'grid', gap: 3, fontSize: 12 }}>
              <Result ok={item.ok} text={`TLS ${item.port}: ${item.message}`} />
              {item.certificate && <div style={{ opacity: .75, overflowWrap: 'anywhere' }}>Subject: {item.certificate.subject || '—'} · Valid to: {item.certificate.validTo || '—'} · SHA-256: {item.certificate.fingerprint256 || '—'}</div>}
            </div>)}
          </Section>
          <Section title="6. mDNS discovery (UDP 5353)">
            {report.mdns.length ? report.mdns.map((item, i) => <div key={i} style={{ fontSize: 12 }}>{item.host ? <Result ok text={`${item.host} · ${item.url}`} /> : item.error || 'No trusted service announcement received.'}</div>) : <Result ok={false} text="No DTIT Central announcement found. Multicast may be blocked." />}
          </Section>
          <div style={{ fontSize: 11, opacity: .65 }}>The report excludes passwords, tokens, private keys and database paths. A TLS warning on port 8788 is diagnostic only; verify the License Server protocol and deployment configuration.</div>
          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 8 }}>
            <button type="button" onClick={exportReport}>Export JSON report</button>
            <button type="button" onClick={() => setOpen(false)}>Close</button>
          </div>
        </>}
      </section>
    </div>}
  </>;
}
