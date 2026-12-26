import { useEffect, useState } from 'react';

type ConnectionStatus = {
  configured: boolean;
  hostname: string;
  online: boolean;
  lastSuccessAt: number | null;
  lastError: string | null;
  retryCount: number;
  nextRetryAt: number | null;
  networkChangedAt: number | null;
};

const initialStatus: ConnectionStatus = {
  configured: false, hostname: '', online: false, lastSuccessAt: null,
  lastError: null, retryCount: 0, nextRetryAt: null, networkChangedAt: null,
};

function formatTime(value: number | null): string {
  if (!value) return 'Never';
  return new Date(value).toLocaleTimeString();
}

export function CentralConnectionStatus() {
  const api = window.electronAPI?.central;
  const [status, setStatus] = useState<ConnectionStatus>(initialStatus);
  const [now, setNow] = useState(Date.now());

  useEffect(() => {
    if (!window.electronAPI?.centralClientMode || !api?.getConnectionStatus) return;
    let active = true;
    const refresh = async () => {
      try {
        const next = await api.getConnectionStatus();
        if (active) setStatus(next);
      } catch {
        // Status display must never interrupt the repair workspace.
      }
    };
    void refresh();
    const poll = window.setInterval(() => {
      setNow(Date.now());
      void refresh();
    }, 2000);
    return () => {
      active = false;
      window.clearInterval(poll);
    };
  }, [api]);

  if (!window.electronAPI?.centralClientMode || !status.configured) return null;

  const stateLabel = status.online ? 'Connected' : status.lastSuccessAt ? 'Reconnecting' : 'Connecting';
  const retrySeconds = status.nextRetryAt ? Math.max(0, Math.ceil((status.nextRetryAt - now) / 1000)) : null;
  const dotColor = status.online ? '#22c55e' : '#f59e0b';

  return (
    <div role="status" aria-live="polite" data-testid="central-connection-status"
      title={status.lastError || 'Central Server connection status'}
      style={{ position: 'fixed', zIndex: 9000, right: 14, bottom: 42, display: 'flex', flexDirection: 'column', gap: 4, maxWidth: 310, padding: '8px 11px', borderRadius: 9, color: '#f8fafc', background: '#111827ed', border: '1px solid #475569', boxShadow: '0 4px 18px #0005', fontSize: 11 }}>
      <div style={{ display: 'flex', alignItems: 'center', gap: 7, fontWeight: 700 }}>
        <span aria-hidden="true" style={{ width: 8, height: 8, borderRadius: 99, background: dotColor, boxShadow: `0 0 0 3px ${dotColor}22` }} />
        <span>Central Server · {stateLabel}</span>
      </div>
      <div style={{ opacity: .8, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{status.hostname}</div>
      <div style={{ opacity: .75 }}>Last successful connection: {formatTime(status.lastSuccessAt)}</div>
      {!status.online && <div style={{ color: '#fcd34d' }}>Retry {status.retryCount}{retrySeconds !== null ? ` · next check in ${retrySeconds}s` : ''}</div>}
      {status.networkChangedAt && <div style={{ opacity: .65 }}>Network changed: {formatTime(status.networkChangedAt)}</div>}
    </div>
  );
}
