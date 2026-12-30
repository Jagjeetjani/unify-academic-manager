import { useEffect, useState } from 'react';
import { UploadCloud } from 'lucide-react';
import type { AppUpdateConfig, FeatureFlagsConfig } from '../types';
import { adminApi } from '../api';

interface UpdateFlagsViewProps {
  connected: boolean;
  initialUpdate: AppUpdateConfig;
  initialFlags: FeatureFlagsConfig;
  onUpdatePublished: (next: AppUpdateConfig, versionNumber: string | null) => void;
  onFlagsPublished: (next: FeatureFlagsConfig, versionNumber: string | null) => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

export function UpdateFlagsView({
  connected,
  initialUpdate,
  initialFlags,
  onUpdatePublished,
  onFlagsPublished,
  onToast,
}: UpdateFlagsViewProps) {
  const [updateForm, setUpdateForm] = useState(initialUpdate);
  const [flagsForm, setFlagsForm] = useState(initialFlags);
  const [savingUpdate, setSavingUpdate] = useState(false);
  const [savingFlags, setSavingFlags] = useState(false);

  useEffect(() => setUpdateForm(initialUpdate), [initialUpdate]);
  useEffect(() => setFlagsForm(initialFlags), [initialFlags]);

  async function saveUpdate() {
    setSavingUpdate(true);
    try {
      const res = await adminApi.publishConfigKey('app_update_json', updateForm);
      onUpdatePublished(updateForm, res.versionNumber);
      onToast('App Update metadata published.');
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Failed to save update config.', 'error');
    } finally {
      setSavingUpdate(false);
    }
  }

  async function saveFlags() {
    setSavingFlags(true);
    try {
      const res = await adminApi.publishConfigKey('feature_flags_json', flagsForm);
      onFlagsPublished(flagsForm, res.versionNumber);
      onToast('Feature flags published.');
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Failed to save feature flags.', 'error');
    } finally {
      setSavingFlags(false);
    }
  }

  return (
    <div className="grid gap-6 xl:grid-cols-2">
      <div className="space-y-4 rounded-2xl border border-white/8 bg-[#141418] p-5">
        <h3 className="text-sm font-semibold text-white">App Update Metadata</h3>
        <div className="grid gap-3 sm:grid-cols-2">
          <div>
            <label className="mb-1 block text-xs text-zinc-400">Latest Version</label>
            <input
              value={updateForm.latestVersion}
              onChange={(e) => setUpdateForm({ ...updateForm, latestVersion: e.target.value })}
              placeholder="1.0.0"
              className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-sm text-white"
            />
          </div>
          <div>
            <label className="mb-1 block text-xs text-zinc-400">Min Supported Version</label>
            <input
              value={updateForm.minSupportedVersion}
              onChange={(e) =>
                setUpdateForm({ ...updateForm, minSupportedVersion: e.target.value })
              }
              placeholder="1.0.0"
              className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-sm text-white"
            />
          </div>
        </div>
        <div>
          <label className="mb-1 block text-xs text-zinc-400">HTTPS Update URL</label>
          <input
            value={updateForm.updateUrl}
            onChange={(e) => setUpdateForm({ ...updateForm, updateUrl: e.target.value })}
            placeholder="https://github.com/..."
            className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-sm text-white"
          />
        </div>
        <div>
          <label className="mb-1 block text-xs text-zinc-400">Release Notes</label>
          <textarea
            rows={2}
            value={updateForm.notes}
            onChange={(e) => setUpdateForm({ ...updateForm, notes: e.target.value })}
            placeholder="Brief changelog shown on the Update Available card."
            className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-sm text-white"
          />
        </div>
        <button
          disabled={!connected || savingUpdate}
          onClick={saveUpdate}
          className="inline-flex items-center gap-2 rounded-xl bg-[#0A84FF] px-4 py-2 text-xs font-semibold text-white hover:bg-[#0070e0] disabled:opacity-40"
        >
          <UploadCloud className="h-4 w-4" /> {savingUpdate ? 'Saving...' : 'Publish Update Config'}
        </button>
      </div>

      <div className="space-y-4 rounded-2xl border border-white/8 bg-[#141418] p-5">
        <h3 className="text-sm font-semibold text-white">Remote Feature Flags</h3>
        <div className="space-y-3">
          {[
            {
              key: 'maintenanceMode' as const,
              title: 'Maintenance Mode',
              desc: 'Signals clients when CUIMS or campus services are undergoing maintenance.',
            },
            {
              key: 'adsEnabled' as const,
              title: 'Ads Enabled',
              desc: 'Kept off for the ad-free Spark beta experience.',
            },
          ].map((flag) => (
            <label
              key={flag.key}
              className="flex cursor-pointer items-center justify-between gap-4 rounded-xl border border-white/8 bg-[#0A0A0C] p-3.5"
            >
              <div>
                <div className="text-sm font-medium text-white">{flag.title}</div>
                <p className="mt-0.5 text-xs text-zinc-500">{flag.desc}</p>
              </div>
              <input
                type="checkbox"
                checked={Boolean(flagsForm[flag.key])}
                onChange={(e) => setFlagsForm({ ...flagsForm, [flag.key]: e.target.checked })}
                className="h-5 w-5 shrink-0 accent-[#0A84FF]"
              />
            </label>
          ))}
        </div>
        <button
          disabled={!connected || savingFlags}
          onClick={saveFlags}
          className="inline-flex items-center gap-2 rounded-xl bg-[#0A84FF] px-4 py-2 text-xs font-semibold text-white hover:bg-[#0070e0] disabled:opacity-40"
        >
          <UploadCloud className="h-4 w-4" /> {savingFlags ? 'Saving...' : 'Publish Feature Flags'}
        </button>
      </div>
    </div>
  );
}
