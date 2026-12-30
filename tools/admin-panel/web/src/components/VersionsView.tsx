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
    <div className="overflow-hidden rounded-2xl border border-white/8 bg-[#141418]">
      <table className="w-full text-left text-xs">
        <thead className="border-b border-white/8 bg-white/[0.02] text-zinc-400">
          <tr>
            <th className="px-4 py-3 font-medium">Version</th>
            <th className="px-4 py-3 font-medium">Updated At</th>
            <th className="px-4 py-3 font-medium">Origin / Type</th>
            <th className="px-4 py-3 text-right font-medium">Action</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-white/6">
          {versions.length === 0 ? (
            <tr>
              <td colSpan={4} className="px-4 py-8 text-center text-zinc-500">
                {connected ? 'No versions available.' : 'Connect Firebase Admin key to view history.'}
              </td>
            </tr>
          ) : (
            versions.map((v) => {
              const isCurrent = v.versionNumber === currentVersion;
              return (
                <tr key={v.versionNumber} className="hover:bg-white/[0.02]">
                  <td className="px-4 py-3 font-semibold text-white">
                    v{v.versionNumber}{' '}
                    {isCurrent && (
                      <span className="ml-1.5 rounded-full bg-emerald-500/15 px-2 py-0.5 text-[10px] font-medium text-emerald-300">
                        Active
                      </span>
                    )}
                  </td>
                  <td className="px-4 py-3 text-zinc-300">
                    {v.updateTime ? new Date(v.updateTime).toLocaleString() : '—'}
                  </td>
                  <td className="px-4 py-3 text-zinc-400">
                    {[v.updateOrigin, v.updateType].filter(Boolean).join(' · ') || '—'}
                  </td>
                  <td className="px-4 py-3 text-right">
                    <button
                      disabled={!connected || isCurrent}
                      onClick={() => setTarget(v.versionNumber)}
                      className="inline-flex items-center gap-1 rounded-lg border border-white/10 bg-white/5 px-2.5 py-1 text-[11px] font-medium text-zinc-200 hover:bg-amber-500/15 hover:text-amber-300 disabled:cursor-not-allowed disabled:opacity-35"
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

      {target && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
          <div className="w-full max-w-sm rounded-2xl border border-white/10 bg-[#141418] p-5">
            <div className="flex items-start gap-3">
              <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl bg-amber-500/15 text-amber-400">
                <AlertTriangle className="h-5 w-5" />
              </div>
              <div>
                <h3 className="text-sm font-semibold text-white">Rollback to v{target}?</h3>
                <p className="mt-1 text-xs text-zinc-400">
                  Firebase will publish a new active version restoring the parameters from v{target}.
                </p>
              </div>
            </div>
            <div className="mt-5 flex justify-end gap-2">
              <button
                onClick={() => setTarget(null)}
                className="rounded-lg border border-white/10 px-3 py-1.5 text-xs text-zinc-300"
              >
                Cancel
              </button>
              <button
                disabled={busy}
                onClick={confirmRollback}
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
