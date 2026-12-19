'use client';

import { textFor } from '../lib/text';
import { useEffect, useRef, useState } from 'react';
import { Icon } from './icon';

/**
 * A refresh button with the time of the last update. It also refreshes by itself every
 * `everySeconds` while the page is visible.
 */
export function RefreshBar({ refresh, everySeconds = 30, locale = 'en' }: { refresh: () => Promise<boolean>; everySeconds?: number; locale?: string }) {
  const tx = textFor(locale);
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const [updated, setUpdated] = useState<string>('');
  const latest = useRef(refresh);
  useEffect(() => {
    latest.current = refresh;
  }, [refresh]);
  const running = useRef(false);

  const run = async () => {
    if (running.current) return;
    running.current = true;
    setBusy(true);
    try {
      const ok = await latest.current();
      setFailed(!ok);
      if (ok) setUpdated(new Date().toLocaleTimeString('en-IN', { hour: '2-digit', minute: '2-digit', second: '2-digit' }));
    } catch {
      setFailed(true);
    } finally {
      running.current = false;
      setBusy(false);
    }
  };

  useEffect(() => {
    const timer = setInterval(() => {
      if (!document.hidden) void run();
    }, everySeconds * 1000);
    return () => clearInterval(timer);
    // `run` only reads refs and state setters, so the timer does not need restarting
  }, [everySeconds]);

  return (
    <div className="row rw bt" style={{ marginTop: '12px' }}>
      <span className="sm m" role="status">
        {failed ? tx('Could not refresh. Showing the last information.') : updated ? tx('Updated {time}', { time: updated }) : tx('Updates every {seconds} seconds', { seconds: String(everySeconds) })}
      </span>
      <button type="button" className="cta gh sm" onClick={() => void run()} disabled={busy}>
        <Icon name="refresh" size={16} />
        {busy ? tx('Refreshing...') : tx('Refresh')}
      </button>
    </div>
  );
}
