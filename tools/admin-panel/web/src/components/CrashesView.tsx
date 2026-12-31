import { useCallback, useEffect, useState } from 'react';
import { Bug, ExternalLink, RefreshCw } from 'lucide-react';
import { adminApi } from '../api';
import type { CrashesResponse } from '../types';

interface CrashesViewProps {
  connected: boolean;
}

export function CrashesView({ connected }: CrashesViewProps) {
  const [data, setData] = useState<CrashesResponse | null>(null);
  const [loading, setLoading] = useState(false);

  const load = useCallback(async () => {
    if (!connected) return;
    setLoading(true);
    try {
      const res = await adminApi.getCrashes();
      setData(res);
    } finally {
      setLoading(false);
    }
  }, [connected]);

  useEffect(() => {
    void load();
  }, [load]);

  const consoleUrl =
    data?.consoleUrl || 'https://console.firebase.google.com/project/unify-cu-app/crashlytics';

  return (
    <div className="space-y-4">
      <div className="apple-card flex flex-wrap items-center justify-between gap-3 p-4">
        <div>
          <h3 className="text-sm font-semibold">Crashlytics Issues</h3>
          <p className="text-xs" style={{ color: 'var(--text-muted)' }}>
            Reads open issues via Crashlytics REST API (zero PII)
          </p>
        </div>
        <div className="flex gap-2">
          <button
            onClick={() => void load()}
            disabled={!connected || loading}
            className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium apple-btn-secondary disabled:opacity-40"
          >
            <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
            Refresh
          </button>
          <a
            href={consoleUrl}
            target="_blank"
            rel="noreferrer"
            className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-semibold apple-btn-primary"
          >
            Open Crashlytics Console <ExternalLink className="h-3.5 w-3.5" />
          </a>
        </div>
      </div>

      {!connected ? (
        <div className="apple-card p-8 text-center text-xs" style={{ color: 'var(--text-muted)' }}>
          Connect Firebase Admin credentials to inspect Crashlytics.
        </div>
      ) : data && !data.available ? (
        <div className="apple-card p-6 space-y-2">
          <div className="flex items-center gap-2 text-sm font-semibold">
            <Bug className="h-4 w-4 text-amber-500" />
            Direct API Access Unavailable
          </div>
          <p className="text-xs leading-relaxed" style={{ color: 'var(--text-muted)' }}>
            {data.reason || 'Crashlytics REST API is not enabled for this project/service account.'}
          </p>
          <p className="text-[11px]" style={{ color: 'var(--text-subtle)' }}>
            Crash reports are still actively collected from mobile builds. Use the button above to view stack traces in Firebase Console.
          </p>
        </div>
      ) : data && data.issues.length === 0 ? (
        <div className="apple-card p-8 text-center text-xs" style={{ color: 'var(--text-muted)' }}>
          No open Crashlytics issues found.
        </div>
      ) : (
        <div className="space-y-2.5">
          {(data?.issues || []).map((issue, idx) => (
            <div key={issue.name || idx} className="apple-card p-4">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <div className="text-sm font-semibold">{issue.title || 'Crash Issue'}</div>
                <span className="rounded-full bg-red-500/15 px-2.5 py-0.5 text-[10.5px] font-medium text-red-600 dark:text-red-400">
                  {issue.state || 'OPEN'}
                </span>
              </div>
              {issue.subtitle && (
                <p className="mt-1 text-xs" style={{ color: 'var(--text-muted)' }}>
                  {issue.subtitle}
                </p>
              )}
              <div className="mt-2 flex gap-4 text-[11px] tabular-nums" style={{ color: 'var(--text-subtle)' }}>
                <span>Events: {issue.eventCount ?? '—'}</span>
                <span>Users: {issue.affectedUsersCount ?? '—'}</span>
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}
