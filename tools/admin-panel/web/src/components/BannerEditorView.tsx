import { useEffect, useState } from 'react';
import { Sparkles, Megaphone, Trash2, UploadCloud } from 'lucide-react';
import { ALLOWLISTED_ROUTES, type HomeBannerConfig } from '../types';
import { adminApi } from '../api';

const TONES: Array<{ id: HomeBannerConfig['tone']; label: string; border: string; badge: string; accent: string }> = [
  { id: 'info', label: 'Info (Blue)', border: 'border-[#0A84FF]/30', badge: 'bg-[#0A84FF]/15 text-sky-300', accent: 'bg-[#0A84FF]' },
  { id: 'warning', label: 'Warning (Amber)', border: 'border-amber-500/30', badge: 'bg-amber-500/15 text-amber-300', accent: 'bg-amber-400' },
  { id: 'urgent', label: 'Urgent (Red)', border: 'border-red-500/30', badge: 'bg-red-500/15 text-red-300', accent: 'bg-red-500' },
  { id: 'success', label: 'Success (Green)', border: 'border-emerald-500/30', badge: 'bg-emerald-500/15 text-emerald-300', accent: 'bg-emerald-400' },
];

interface BannerEditorViewProps {
  connected: boolean;
  initial: HomeBannerConfig;
  onPublished: (next: HomeBannerConfig, versionNumber: string | null) => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

export function BannerEditorView({
  connected,
  initial,
  onPublished,
  onToast,
}: BannerEditorViewProps) {
  const [form, setForm] = useState<HomeBannerConfig>(initial);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    setForm(initial);
  }, [initial]);

  const toneMeta = TONES.find((t) => t.id === form.tone) || TONES[0];

  function generateId() {
    const stamp = new Date().toISOString().replace(/[-:TZ.]/g, '').slice(0, 12);
    setForm((prev) => ({ ...prev, id: `banner-${stamp}` }));
  }

  async function publish(next: HomeBannerConfig, message: string) {
    setSaving(true);
    try {
      const res = await adminApi.publishConfigKey('home_banner_json', next);
      onPublished(next, res.versionNumber);
      onToast(message);
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Failed to publish banner.', 'error');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="grid gap-6 xl:grid-cols-12">
      <div className="space-y-4 rounded-2xl border border-white/8 bg-[#141418] p-5 xl:col-span-7">
        <div>
          <label className="mb-1.5 block text-xs font-medium text-zinc-400">Banner ID</label>
          <div className="flex gap-2">
            <input
              value={form.id}
              onChange={(e) => setForm({ ...form, id: e.target.value })}
              placeholder="banner-20261230"
              className="flex-1 rounded-xl border border-white/10 bg-[#0A0A0C] px-3.5 py-2.5 text-sm text-white placeholder-zinc-600 focus:border-[#0A84FF] focus:outline-none"
            />
            <button
              onClick={generateId}
              className="inline-flex shrink-0 items-center gap-1.5 rounded-xl border border-white/10 bg-white/5 px-3 py-2 text-xs font-medium text-zinc-200 hover:bg-white/10"
            >
              <Sparkles className="h-3.5 w-3.5 text-[#0A84FF]" /> New ID
            </button>
          </div>
          <p className="mt-1 text-[11px] text-zinc-500">
            Changing the ID makes the banner reappear for users who dismissed the previous one.
          </p>
        </div>

        <div>
          <label className="mb-1.5 block text-xs font-medium text-zinc-400">Title</label>
          <input
            value={form.title}
            onChange={(e) => setForm({ ...form, title: e.target.value })}
            placeholder="e.g. Library Extended Hours"
            className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3.5 py-2.5 text-sm text-white placeholder-zinc-600 focus:border-[#0A84FF] focus:outline-none"
          />
        </div>

        <div>
          <label className="mb-1.5 block text-xs font-medium text-zinc-400">Body</label>
          <textarea
            rows={2}
            value={form.body}
            onChange={(e) => setForm({ ...form, body: e.target.value })}
            placeholder="Open until 11 PM during final exam week."
            className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3.5 py-2.5 text-sm text-white placeholder-zinc-600 focus:border-[#0A84FF] focus:outline-none"
          />
        </div>

        <div className="grid gap-4 sm:grid-cols-2">
          <div>
            <label className="mb-1.5 block text-xs font-medium text-zinc-400">Tone</label>
            <select
              value={form.tone}
              onChange={(e) =>
                setForm({ ...form, tone: e.target.value as HomeBannerConfig['tone'] })
              }
              className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3.5 py-2.5 text-sm text-white focus:border-[#0A84FF] focus:outline-none"
            >
              {TONES.map((t) => (
                <option key={t.id} value={t.id}>
                  {t.label}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label className="mb-1.5 block text-xs font-medium text-zinc-400">Tap Route</label>
            <select
              value={form.route}
              onChange={(e) => setForm({ ...form, route: e.target.value })}
              className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3.5 py-2.5 text-sm text-white focus:border-[#0A84FF] focus:outline-none"
            >
              {ALLOWLISTED_ROUTES.map((r) => (
                <option key={r.value || 'none'} value={r.value}>
                  {r.label}
                </option>
              ))}
            </select>
          </div>
        </div>

        <label className="flex cursor-pointer items-center gap-2.5 pt-1 text-xs text-zinc-300">
          <input
            type="checkbox"
            checked={form.dismissible}
            onChange={(e) => setForm({ ...form, dismissible: e.target.checked })}
            className="h-4 w-4 rounded accent-[#0A84FF]"
          />
          Allow students to dismiss this banner
        </label>

        <div className="flex flex-wrap gap-2.5 pt-2">
          <button
            disabled={!connected || saving || !form.id.trim() || (!form.title.trim() && !form.body.trim())}
            onClick={() => publish(form, 'Home Banner published live.')}
            className="inline-flex items-center gap-2 rounded-xl bg-[#0A84FF] px-4 py-2.5 text-sm font-semibold text-white hover:bg-[#0070e0] disabled:cursor-not-allowed disabled:opacity-40"
          >
            <UploadCloud className="h-4 w-4" /> Publish Banner
          </button>
          <button
            disabled={!connected || saving}
            onClick={() =>
              publish(
                { id: '', title: '', body: '', route: '', tone: 'info', dismissible: true },
                'Home Banner cleared.',
              )
            }
            className="inline-flex items-center gap-2 rounded-xl border border-white/10 bg-white/5 px-4 py-2.5 text-sm font-medium text-zinc-300 hover:bg-red-500/15 hover:text-red-300 disabled:opacity-40"
          >
            <Trash2 className="h-4 w-4" /> Disable / Clear Banner
          </button>
        </div>
      </div>

      <div className="rounded-2xl border border-white/8 bg-[#141418] p-5 xl:col-span-5">
        <div className="mb-3 flex items-center justify-between">
          <span className="text-xs font-semibold uppercase tracking-wider text-zinc-400">
            In-App Home Preview
          </span>
          <span className={`rounded-full px-2 py-0.5 text-[10px] font-medium ${toneMeta.badge}`}>
            {form.id.trim() ? 'Will display' : 'Hidden'}
          </span>
        </div>

        <div className="rounded-2xl border border-white/6 bg-[#0A0A0C] p-4">
          <div className={`flex overflow-hidden rounded-2xl border bg-[#1C1C1E] ${toneMeta.border}`}>
            <div className={`w-1 shrink-0 ${toneMeta.accent}`} />
            <div className="flex flex-1 items-center gap-3 px-3 py-2.5">
              <Megaphone className="h-4.5 w-4.5 shrink-0 text-zinc-200" />
              <div className="min-w-0 flex-1">
                <div className="truncate text-[13.5px] font-semibold text-white">
                  {form.title.trim() || 'Announcement title'}
                </div>
                <div className="line-clamp-2 text-[12px] text-zinc-400">
                  {form.body.trim() || 'Short announcement body shown on Unify Home.'}
                </div>
              </div>
              {form.dismissible && <span className="px-1 text-xs text-zinc-500">✕</span>}
            </div>
          </div>
        </div>
      </div>
    </div>
  );
}
