import { useState } from 'react';
import { RotateCcw, AlertTriangle } from 'lucide-react';
import type { RemoteConfigVersion } from '../types';
import { adminApi } from '../api';

interface VersionsViewProps {
  connected: boolean;
  versions: RemoteConfigVersion[];
  currentVersion: string | null;
  onRolledBack: () => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

export function VersionsView({
  connected,
  versions,
  currentVersion,
  onRolledBack,
  onToast,
}: VersionsViewProps) {
  const [target, setTarget] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function confirmRollback() {
    if (!target) return;
    setBusy(true);
    try {
      await adminApi.rollback(Number(target));
      onToast(`Rolled back Remote Config to v${target}.`);
      setTarget(null);
      onRolledBack();
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Rollback failed.', 'error');
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="apple-card overflow-hidden">
      <div className="overflow-x-auto">
        <table className="w-full text-left text-xs">
          <thead
            className="border-b"
            style={{ borderColor: 'var(--border)', color: 'var(--text-muted)' }}
          >
            <tr>
              <th className="px-4 py-3 font-medium">Version</th>
              <th className="px-4 py-3 font-medium">Updated At</th>
              <th className="px-4 py-3 font-medium">Origin / Description</th>
              <th className="px-4 py-3 text-right font-medium">Action</th>
            </tr>
          </thead>
          <tbody className="divide-y" style={{ borderColor: 'var(--border)' }}>
            {versions.length === 0 ? (
              <tr>
                <td colSpan={4} className="px-4 py-8 text-center" style={{ color: 'var(--text-muted)' }}>
                  {connected ? 'No versions available.' : 'Connect Firebase Admin key to view history.'}
                </td>
              </tr>
            ) : (
              versions.map((v) => {
                const isCurrent = v.versionNumber === currentVersion;
                return (
                  <tr key={v.versionNumber}>
                    <td className="px-4 py-3 font-semibold tabular-nums">
                      v{v.versionNumber}{' '}
                      {isCurrent && (
                        <span className="ml-1.5 rounded-full bg-emerald-500/15 px-2 py-0.5 text-[10px] font-medium text-emerald-600 dark:text-emerald-400">
                          Active
                        </span>
                      )}
                    </td>
                    <td className="px-4 py-3 tabular-nums" style={{ color: 'var(--text-muted)' }}>
                      {v.updateTime ? new Date(v.updateTime).toLocaleString() : '—'}
                    </td>
                    <td className="px-4 py-3" style={{ color: 'var(--text-muted)' }}>
                      {[v.updateOrigin, v.updateType, v.description].filter(Boolean).join(' · ') || '—'}
                    </td>
                    <td className="px-4 py-3 text-right">
                      <button
                        disabled={!connected || isCurrent}
                        onClick={() => setTarget(v.versionNumber)}
                        className="inline-flex items-center gap-1 px-2.5 py-1 text-[11px] font-medium apple-btn-secondary disabled:cursor-not-allowed disabled:opacity-35"
                      >
                        <RotateCcw className="h-3 w-3" /> Rollback
                      </button>
                    </td>
                  </tr>
                );
              })
            )}
          </tbody>
        </table>
      </div>

      {target && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 backdrop-blur-sm">
          <div className="apple-card w-full max-w-sm p-5 space-y-4">
            <div className="flex items-start gap-3">
              <AlertTriangle className="h-5 w-5 shrink-0 text-amber-500" />
              <div>
                <h3 className="text-sm font-semibold">Rollback to v{target}?</h3>
                <p className="mt-1 text-xs" style={{ color: 'var(--text-muted)' }}>
                  Publishes a new active version restoring parameters from v{target}.
                </p>
              </div>
            </div>
            <div className="flex justify-end gap-2">
              <button onClick={() => setTarget(null)} className="px-3 py-1.5 text-xs apple-btn-secondary">
                Cancel
              </button>
              <button
                disabled={busy}
                onClick={() => void confirmRollback()}
                className="rounded-lg bg-amber-500 px-3.5 py-1.5 text-xs font-semibold text-black hover:bg-amber-400 disabled:opacity-50"
              >
                {busy ? 'Rolling back...' : 'Confirm Rollback'}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
