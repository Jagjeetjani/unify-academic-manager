import { useEffect, useState } from 'react';
import { Sparkles, Megaphone, Trash2, UploadCloud } from 'lucide-react';
import { ALLOWLISTED_ROUTES, type FeatureFlagsConfig, type HomeBannerConfig } from '../types';
import { adminApi } from '../api';

const TONES: Array<{ id: HomeBannerConfig['tone']; label: string; bar: string }> = [
  { id: 'info', label: 'Info (Blue)', bar: 'bg-[#0A84FF]' },
  { id: 'warning', label: 'Warning (Amber)', bar: 'bg-amber-500' },
  { id: 'urgent', label: 'Urgent (Red)', bar: 'bg-red-500' },
  { id: 'success', label: 'Success (Green)', bar: 'bg-emerald-500' },
];

interface BannerFlagsViewProps {
  connected: boolean;
  initialBanner: HomeBannerConfig;
  initialFlags: FeatureFlagsConfig;
  onBannerPublished: (next: HomeBannerConfig) => void;
  onFlagsPublished: (next: FeatureFlagsConfig) => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

export function BannerFlagsView({
  connected,
  initialBanner,
  initialFlags,
  onBannerPublished,
  onFlagsPublished,
  onToast,
}: BannerFlagsViewProps) {
  const [banner, setBanner] = useState<HomeBannerConfig>(initialBanner);
  const [flags, setFlags] = useState<FeatureFlagsConfig>(initialFlags);
  const [savingBanner, setSavingBanner] = useState(false);
  const [savingFlags, setSavingFlags] = useState(false);

  useEffect(() => setBanner(initialBanner), [initialBanner]);
  useEffect(() => setFlags(initialFlags), [initialFlags]);

  const toneMeta = TONES.find((t) => t.id === banner.tone) || TONES[0];

  function generateId() {
    const stamp = new Date().toISOString().replace(/[-:TZ.]/g, '').slice(0, 12);
    setBanner((prev) => ({ ...prev, id: `banner-${stamp}` }));
  }

  async function publishBanner(next: HomeBannerConfig, msg: string) {
    setSavingBanner(true);
    try {
      await adminApi.publishConfigKey('home_banner_json', next);
      onBannerPublished(next);
      onToast(msg);
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Failed to publish banner.', 'error');
    } finally {
      setSavingBanner(false);
    }
  }

  async function saveFlags(next: FeatureFlagsConfig) {
    setFlags(next);
    setSavingFlags(true);
    try {
      await adminApi.publishConfigKey('feature_flags_json', next);
      onFlagsPublished(next);
      onToast('Feature flags published live.');
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Failed to update flags.', 'error');
    } finally {
      setSavingFlags(false);
    }
  }

  const flagItems: Array<{ key: keyof FeatureFlagsConfig; title: string; desc: string }> = [
    {
      key: 'maintenanceMode',
      title: 'Maintenance Mode',
      desc: 'Signals students when CUIMS or campus services are undergoing maintenance.',
    },
    {
      key: 'duoEnabled',
      title: 'Duo Mode Enabled',
      desc: 'Instant kill switch for 1-to-1 schedule pairing and sync.',
    },
    {
      key: 'wrappedEnabled',
      title: 'Semester Wrapped Enabled',
      desc: 'Controls availability of the seasonal Semester Wrapped summary.',
    },
  ];

  return (
    <div className="space-y-6">
      <div className="grid gap-5 xl:grid-cols-12">
        <div className="apple-card space-y-4 p-5 xl:col-span-7">
          <h3 className="text-sm font-semibold">Home Announcement Banner</h3>
          <div>
            <label className="mb-1 block text-xs" style={{ color: 'var(--text-muted)' }}>
              Banner ID
            </label>
            <div className="flex gap-2">
              <input
                value={banner.id}
                onChange={(e) => setBanner({ ...banner, id: e.target.value })}
                placeholder="banner-20261231"
                className="apple-input flex-1 px-3 py-2 text-xs"
              />
              <button
                onClick={generateId}
                className="inline-flex items-center gap-1.5 px-3 py-2 text-xs font-medium apple-btn-secondary"
              >
                <Sparkles className="h-3.5 w-3.5" style={{ color: 'var(--accent)' }} /> New ID
              </button>
            </div>
          </div>

          <input
            value={banner.title}
            onChange={(e) => setBanner({ ...banner, title: e.target.value })}
            placeholder="Banner title"
            className="apple-input w-full px-3 py-2 text-sm"
          />
          <textarea
            rows={2}
            value={banner.body}
            onChange={(e) => setBanner({ ...banner, body: e.target.value })}
            placeholder="Short announcement shown on Home."
            className="apple-input w-full px-3 py-2 text-sm"
          />

          <div className="grid gap-3 sm:grid-cols-2">
            <select
              value={banner.tone}
              onChange={(e) => setBanner({ ...banner, tone: e.target.value as HomeBannerConfig['tone'] })}
              className="apple-input px-3 py-2 text-xs"
            >
              {TONES.map((t) => (
                <option key={t.id} value={t.id}>{t.label}</option>
              ))}
            </select>
            <select
              value={banner.route}
              onChange={(e) => setBanner({ ...banner, route: e.target.value })}
              className="apple-input px-3 py-2 text-xs"
            >
              {ALLOWLISTED_ROUTES.map((r) => (
                <option key={r.value || 'none'} value={r.value}>{r.label}</option>
              ))}
            </select>
          </div>

          <label className="flex cursor-pointer items-center gap-2 text-xs" style={{ color: 'var(--text-muted)' }}>
            <input
              type="checkbox"
              checked={banner.dismissible}
              onChange={(e) => setBanner({ ...banner, dismissible: e.target.checked })}
              className="h-4 w-4 rounded accent-[#0A84FF]"
            />
            Allow students to dismiss
          </label>

          <div className="flex flex-wrap gap-2">
            <button
              disabled={!connected || savingBanner || !banner.id.trim() || (!banner.title.trim() && !banner.body.trim())}
              onClick={() => void publishBanner(banner, 'Home Banner published live.')}
              className="inline-flex items-center gap-1.5 px-4 py-2 text-xs font-semibold apple-btn-primary disabled:opacity-40"
            >
              <UploadCloud className="h-4 w-4" /> Publish Banner
            </button>
            <button
              disabled={!connected || savingBanner}
              onClick={() =>
                void publishBanner(
                  { id: '', title: '', body: '', route: '', tone: 'info', dismissible: true },
                  'Home Banner cleared.',
                )
              }
              className="inline-flex items-center gap-1.5 px-3.5 py-2 text-xs font-medium apple-btn-secondary disabled:opacity-40"
            >
              <Trash2 className="h-3.5 w-3.5" /> Clear Banner
            </button>
          </div>
        </div>

        <div className="apple-card p-5 xl:col-span-5 space-y-4">
          <div className="text-xs font-semibold uppercase tracking-wider" style={{ color: 'var(--text-subtle)' }}>
            In-App Preview
          </div>
          <div
            className="overflow-hidden rounded-2xl border flex"
            style={{ backgroundColor: 'var(--input-bg)', borderColor: 'var(--border)' }}
          >
            <div className={`w-1 shrink-0 ${toneMeta.bar}`} />
            <div className="flex flex-1 items-center gap-3 px-3.5 py-3">
              <Megaphone className="h-4 w-4 shrink-0" style={{ color: 'var(--text)' }} />
              <div className="min-w-0 flex-1">
                <div className="truncate text-[13.5px] font-semibold">
                  {banner.title.trim() || 'Announcement title'}
                </div>
                <div className="text-xs" style={{ color: 'var(--text-muted)' }}>
                  {banner.body.trim() || 'Short announcement body shown on Unify Home.'}
                </div>
              </div>
              {banner.dismissible && (
                <span className="text-xs" style={{ color: 'var(--text-subtle)' }}>✕</span>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* Instant Feature Kill Switches */}
      <div className="apple-card p-5 space-y-3">
        <div className="flex items-center justify-between">
          <div>
            <h3 className="text-sm font-semibold">Instant Feature Kill Switches</h3>
            <p className="text-xs" style={{ color: 'var(--text-muted)' }}>
              Changes publish immediately via Firebase Remote Config
            </p>
          </div>
          {savingFlags && (
            <span className="text-xs" style={{ color: 'var(--text-subtle)' }}>Saving...</span>
          )}
        </div>
        <div className="grid gap-3 md:grid-cols-3">
          {flagItems.map((item) => {
            const defaultVal = item.key !== 'maintenanceMode';
            const checked =
              typeof flags[item.key] === 'boolean' ? Boolean(flags[item.key]) : defaultVal;
            return (
              <label
                key={item.key}
                className="flex cursor-pointer items-start justify-between gap-3 rounded-xl border p-3.5"
                style={{ backgroundColor: 'var(--input-bg)', borderColor: 'var(--border)' }}
              >
                <div>
                  <div className="text-[13px] font-semibold">{item.title}</div>
                  <p className="mt-0.5 text-[11.5px]" style={{ color: 'var(--text-muted)' }}>
                    {item.desc}
                  </p>
                </div>
                <input
                  type="checkbox"
                  disabled={!connected || savingFlags}
                  checked={checked}
                  onChange={(e) => void saveFlags({ ...flags, [item.key]: e.target.checked })}
                  className="mt-0.5 h-4 w-4 shrink-0 accent-[#0A84FF]"
                />
              </label>
            );
          })}
        </div>
      </div>
    </div>
  );
}
