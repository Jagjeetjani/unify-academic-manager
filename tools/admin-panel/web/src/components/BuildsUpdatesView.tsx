import { useCallback, useEffect, useState } from 'react';
import { HardDrive, RefreshCw, UploadCloud, FolderSync, CheckCircle2, Smartphone } from 'lucide-react';
import { adminApi } from '../api';
import type { AppUpdateConfig, BuildArtifact, BuildsResponse, SyncRepoResult } from '../types';

interface BuildsUpdatesViewProps {
  connected: boolean;
  initialUpdate: AppUpdateConfig;
  onUpdatePublished: (next: AppUpdateConfig) => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

function formatMb(bytes: number) {
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

export function BuildsUpdatesView({
  connected,
  initialUpdate,
  onUpdatePublished,
  onToast,
}: BuildsUpdatesViewProps) {
  const [builds, setBuilds] = useState<BuildsResponse | null>(null);
  const [updateForm, setUpdateForm] = useState<AppUpdateConfig>(initialUpdate);
  const [savingUpdate, setSavingUpdate] = useState(false);
  const [syncingRepo, setSyncingRepo] = useState(false);
  const [syncResults, setSyncResults] = useState<SyncRepoResult[] | null>(null);

  useEffect(() => setUpdateForm(initialUpdate), [initialUpdate]);

  const loadBuilds = useCallback(async () => {
    try {
      const res = await adminApi.getBuilds();
      setBuilds(res);
    } catch {
      setBuilds(null);
    }
  }, []);

  useEffect(() => {
    void loadBuilds();
  }, [loadBuilds]);

  async function saveUpdate() {
    setSavingUpdate(true);
    try {
      await adminApi.publishConfigKey('app_update_json', updateForm);
      onUpdatePublished(updateForm);
      onToast('App Update metadata published.');
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Failed to save update config.', 'error');
    } finally {
      setSavingUpdate(false);
    }
  }

  async function handleSyncRepo() {
    setSyncingRepo(true);
    try {
      const res = await adminApi.syncRepo();
      setSyncResults(res.results);
      onToast('Live Remote Config JSONs synced to config/ and assets/.');
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Repo sync failed.', 'error');
    } finally {
      setSyncingRepo(false);
    }
  }

  const artifacts: BuildArtifact[] = builds ? [builds.android, builds.ios] : [];

  return (
    <div className="space-y-5">
      {/* Local Artifact Cards */}
      <div className="space-y-3">
        <div className="flex items-center justify-between">
          <h3 className="text-sm font-semibold">Local Tester Artifacts</h3>
          <button
            onClick={() => void loadBuilds()}
            className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium apple-btn-secondary"
          >
            <RefreshCw className="h-3.5 w-3.5" /> Refresh
          </button>
        </div>
        <div className="grid gap-4 md:grid-cols-2">
          {artifacts.map((art) => (
            <div key={art.platform} className="apple-card p-5 space-y-2.5">
              <div className="flex items-center justify-between">
                <span className="inline-flex items-center gap-2 text-sm font-semibold">
                  <HardDrive className="h-4 w-4" style={{ color: 'var(--accent)' }} />
                  {art.label}
                </span>
                <span
                  className={`rounded-full px-2.5 py-0.5 text-[10.5px] font-medium ${
                    art.exists
                      ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                      : 'bg-zinc-500/15 text-zinc-500'
                  }`}
                >
                  {art.exists ? formatMb(art.sizeBytes) : 'Missing'}
                </span>
              </div>
              <div className="text-[11px] font-mono" style={{ color: 'var(--text-muted)' }}>
                {art.relPath}
              </div>
              {art.exists && (
                <>
                  <div className="text-[11px]" style={{ color: 'var(--text-subtle)' }}>
                    Updated: {art.updatedAt ? new Date(art.updatedAt).toLocaleString() : '—'}
                  </div>
                  <div
                    className="truncate rounded-lg px-2.5 py-1.5 font-mono text-[10.5px]"
                    style={{ backgroundColor: 'var(--input-bg)', color: 'var(--text-muted)' }}
                    title={art.sha256 || ''}
                  >
                    SHA-256: {art.sha256}
                  </div>
                </>
              )}
            </div>
          ))}
        </div>
      </div>

      {/* app_update_json Editor + Phone Preview */}
      <div className="grid gap-5 xl:grid-cols-12">
        <div className="apple-card space-y-3.5 p-5 xl:col-span-7">
          <h3 className="text-sm font-semibold">App Update Metadata (app_update_json)</h3>
          <div className="grid gap-3 sm:grid-cols-2">
            <div>
              <label className="mb-1 block text-xs" style={{ color: 'var(--text-muted)' }}>
                Latest Version
              </label>
              <input
                value={updateForm.latestVersion}
                onChange={(e) => setUpdateForm({ ...updateForm, latestVersion: e.target.value })}
                placeholder="1.0.0"
                className="apple-input w-full px-3 py-2 text-sm"
              />
            </div>
            <div>
              <label className="mb-1 block text-xs" style={{ color: 'var(--text-muted)' }}>
                Min Supported Version
              </label>
              <input
                value={updateForm.minSupportedVersion}
                onChange={(e) =>
                  setUpdateForm({ ...updateForm, minSupportedVersion: e.target.value })
                }
                placeholder="1.0.0"
                className="apple-input w-full px-3 py-2 text-sm"
              />
            </div>
          </div>
          <input
            value={updateForm.updateUrl}
            onChange={(e) => setUpdateForm({ ...updateForm, updateUrl: e.target.value })}
            placeholder="https://github.com/..."
            className="apple-input w-full px-3 py-2 text-sm"
          />
          <textarea
            rows={2}
            value={updateForm.notes}
            onChange={(e) => setUpdateForm({ ...updateForm, notes: e.target.value })}
            placeholder="Brief changelog shown on the Update Available card."
            className="apple-input w-full px-3 py-2 text-sm"
          />
          <button
            disabled={!connected || savingUpdate}
            onClick={() => void saveUpdate()}
            className="inline-flex items-center gap-1.5 px-4 py-2 text-xs font-semibold apple-btn-primary disabled:opacity-40"
          >
            <UploadCloud className="h-4 w-4" />
            {savingUpdate ? 'Publishing...' : 'Publish Update Config'}
          </button>
        </div>

        <div className="apple-card p-5 xl:col-span-5 space-y-3">
          <div className="flex items-center gap-1.5 text-xs font-semibold uppercase tracking-wider" style={{ color: 'var(--text-subtle)' }}>
            <Smartphone className="h-3.5 w-3.5" /> Student Prompt Preview
          </div>
          <div
            className="rounded-2xl border p-4 space-y-2"
            style={{ backgroundColor: 'var(--input-bg)', borderColor: 'var(--border)' }}
          >
            <div className="text-sm font-semibold">
              Update Available · v{updateForm.latestVersion || '1.0.0'}
            </div>
            <p className="text-xs leading-relaxed" style={{ color: 'var(--text-muted)' }}>
              {updateForm.notes || 'Bug fixes and performance improvements.'}
            </p>
            <div className="pt-1">
              <span className="inline-block rounded-lg px-3 py-1.5 text-[11px] font-semibold text-white" style={{ backgroundColor: 'var(--accent)' }}>
                Update Now
              </span>
            </div>
          </div>
        </div>
      </div>

      {/* Sync Live Remote Config -> Repo */}
      <div className="apple-card p-5 space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-3">
          <div>
            <h3 className="text-sm font-semibold">Sync Live Configs → Repository</h3>
            <p className="text-xs" style={{ color: 'var(--text-muted)' }}>
              Writes live mess_menu, campus_contacts, and academic_calendar JSON to both config/ and apps/mobile/assets/ with SHA-256 verification.
            </p>
          </div>
          <button
            disabled={!connected || syncingRepo}
            onClick={() => void handleSyncRepo()}
            className="inline-flex items-center gap-1.5 px-4 py-2 text-xs font-semibold apple-btn-primary disabled:opacity-40"
          >
            <FolderSync className="h-4 w-4" />
            {syncingRepo ? 'Syncing...' : 'Sync Live Configs → Repo'}
          </button>
        </div>

        {syncResults && (
          <div className="space-y-2 pt-1">
            {syncResults.map((r) => (
              <div
                key={r.file}
                className="flex flex-wrap items-center justify-between gap-2 rounded-xl border px-3 py-2 text-xs"
                style={{ backgroundColor: 'var(--input-bg)', borderColor: 'var(--border)' }}
              >
                <span className="inline-flex items-center gap-1.5 font-medium">
                  <CheckCircle2 className={`h-3.5 w-3.5 ${r.parity ? 'text-emerald-500' : 'text-amber-500'}`} />
                  {r.file}
                </span>
                <span className="font-mono text-[10.5px]" style={{ color: 'var(--text-muted)' }}>
                  {r.synced ? (r.parity ? `PARITY OK · ${r.sha256?.slice(0, 16)}…` : 'Mismatch') : r.error}
                </span>
              </div>
            ))}
          </div>
        )}
      </div>
    </div>
  );
}
