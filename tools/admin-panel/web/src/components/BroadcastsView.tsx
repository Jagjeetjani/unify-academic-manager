import { useState } from 'react';
import { Bell, Send, AlertTriangle, Sparkles } from 'lucide-react';
import { ALLOWLISTED_ROUTES, type BroadcastEntry } from '../types';
import { adminApi } from '../api';

const TOPICS = [
  { id: 'all_users', label: 'All Users' },
  { id: 'hostel_boys', label: 'Boys Hostel' },
  { id: 'hostel_girls', label: 'Girls Hostel' },
  { id: 'day_scholars', label: 'Day Scholars' },
];

const PRESETS = [
  {
    label: 'Results are live!',
    topic: 'all_users',
    title: 'Results are live!',
    body: 'Latest semester results are out on CUIMS. Open Unify to check your SGPA.',
    route: '/academics?tab=results',
  },
  {
    label: 'Working Saturday tomorrow',
    topic: 'all_users',
    title: 'Working Saturday tomorrow',
    body: 'Classes follow the swapped weekday timetable. Check Unify Timetable for details.',
    route: '/timetable',
  },
  {
    label: 'New Unify update',
    topic: 'all_users',
    title: 'New Unify update available',
    body: 'Install the latest build for smoother sync, fixes, and new features.',
    route: '/home',
  },
];

interface BroadcastsViewProps {
  connected: boolean;
  history: BroadcastEntry[];
  onHistoryUpdated: (next: BroadcastEntry[]) => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

export function BroadcastsView({
  connected,
  history,
  onHistoryUpdated,
  onToast,
}: BroadcastsViewProps) {
  const [topic, setTopic] = useState('all_users');
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [route, setRoute] = useState('/notices');
  const [confirmOpen, setConfirmOpen] = useState(false);
  const [sending, setSending] = useState(false);

  const canSend = connected && title.trim().length > 0 && body.trim().length > 0;
  const topicLabel = TOPICS.find((t) => t.id === topic)?.label || topic;

  async function handleSend() {
    setSending(true);
    try {
      const res = await adminApi.sendBroadcast({
        topic,
        title: title.trim(),
        body: body.trim(),
        route,
      });
      onHistoryUpdated(res.history);
      setTitle('');
      setBody('');
      setConfirmOpen(false);
      onToast(`Broadcast sent to ${topicLabel}.`);
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Failed to send broadcast.', 'error');
    } finally {
      setSending(false);
    }
  }

  return (
    <div className="space-y-5">
      <div className="grid gap-5 xl:grid-cols-12">
        <div className="apple-card space-y-4 p-5 xl:col-span-7">
          <div>
            <div className="mb-2 flex items-center gap-1.5 text-[11px] font-semibold uppercase tracking-wider" style={{ color: 'var(--text-subtle)' }}>
              <Sparkles className="h-3.5 w-3.5" style={{ color: 'var(--accent)' }} /> 1-Click Presets
            </div>
            <div className="flex flex-wrap gap-2">
              {PRESETS.map((p) => (
                <button
                  key={p.label}
                  onClick={() => {
                    setTopic(p.topic);
                    setTitle(p.title);
                    setBody(p.body);
                    setRoute(p.route);
                  }}
                  className="px-3 py-1.5 text-xs font-medium apple-btn-secondary"
                >
                  {p.label}
                </button>
              ))}
            </div>
          </div>

          <div>
            <label className="mb-2 block text-xs font-medium" style={{ color: 'var(--text-muted)' }}>
              Audience Topic
            </label>
            <div className="flex flex-wrap gap-2">
              {TOPICS.map((t) => {
                const active = topic === t.id;
                return (
                  <button
                    key={t.id}
                    onClick={() => setTopic(t.id)}
                    className="rounded-full px-3.5 py-1.5 text-xs font-medium transition"
                    style={{
                      backgroundColor: active ? 'var(--accent)' : 'var(--pill-bg)',
                      color: active ? '#ffffff' : 'var(--text-muted)',
                    }}
                  >
                    {t.label}
                  </button>
                );
              })}
            </div>
          </div>

          <div>
            <div className="mb-1 flex justify-between text-xs" style={{ color: 'var(--text-muted)' }}>
              <span>Title</span>
              <span>{title.length}/80</span>
            </div>
            <input
              value={title}
              maxLength={80}
              onChange={(e) => setTitle(e.target.value)}
              placeholder="e.g. Working Saturday tomorrow"
              className="apple-input w-full px-3.5 py-2.5 text-sm"
            />
          </div>

          <div>
            <div className="mb-1 flex justify-between text-xs" style={{ color: 'var(--text-muted)' }}>
              <span>Message Body</span>
              <span>{body.length}/240</span>
            </div>
            <textarea
              value={body}
              maxLength={240}
              rows={3}
              onChange={(e) => setBody(e.target.value)}
              placeholder="Short lock-screen message."
              className="apple-input w-full px-3.5 py-2.5 text-sm"
            />
          </div>

          <select
            value={route}
            onChange={(e) => setRoute(e.target.value)}
            className="apple-input w-full px-3.5 py-2.5 text-sm"
          >
            {ALLOWLISTED_ROUTES.map((r) => (
              <option key={r.value || 'none'} value={r.value}>{r.label}</option>
            ))}
          </select>

          <button
            disabled={!canSend}
            onClick={() => setConfirmOpen(true)}
            className="inline-flex items-center gap-2 px-4 py-2.5 text-sm font-semibold apple-btn-primary disabled:opacity-40"
          >
            <Send className="h-4 w-4" /> Send to {topicLabel}
          </button>
        </div>

        {/* Lock-screen Preview */}
        <div className="apple-card p-5 xl:col-span-5 space-y-3">
          <div className="text-xs font-semibold uppercase tracking-wider" style={{ color: 'var(--text-subtle)' }}>
            Lock-Screen Preview
          </div>
          <div
            className="rounded-2xl border p-4 shadow-sm"
            style={{ backgroundColor: 'var(--input-bg)', borderColor: 'var(--border)' }}
          >
            <div className="flex items-center justify-between text-[11px]" style={{ color: 'var(--text-muted)' }}>
              <span className="inline-flex items-center gap-1.5 font-semibold" style={{ color: 'var(--text)' }}>
                <span className="flex h-4.5 w-4.5 items-center justify-center rounded-md text-white" style={{ backgroundColor: 'var(--accent)' }}>
                  <Bell className="h-3 w-3" />
                </span>
                Unify
              </span>
              <span>now</span>
            </div>
            <div className="mt-2 text-sm font-semibold">
              {title.trim() || 'Notification Title'}
            </div>
            <p className="mt-0.5 text-xs leading-relaxed" style={{ color: 'var(--text-muted)' }}>
              {body.trim() || 'Your announcement preview appears here.'}
            </p>
            <div className="mt-2.5 flex gap-2 text-[10px]">
              <span className="rounded-full px-2 py-0.5" style={{ backgroundColor: 'var(--pill-bg)' }}>
                {topic}
              </span>
              {route && (
                <span className="rounded-full px-2 py-0.5 font-medium" style={{ backgroundColor: 'var(--accent-soft)', color: 'var(--accent)' }}>
                  {route}
                </span>
              )}
            </div>
          </div>
        </div>
      </div>

      {/* Sent History Table */}
      <div className="apple-card overflow-hidden">
        <div className="flex items-center justify-between border-b px-4 py-3" style={{ borderColor: 'var(--border)' }}>
          <h3 className="text-sm font-semibold">Sent Broadcast History</h3>
          <span className="text-xs" style={{ color: 'var(--text-muted)' }}>
            {history.length} logged
          </span>
        </div>
        <div className="overflow-x-auto">
          <table className="w-full text-left text-xs">
            <thead className="border-b" style={{ borderColor: 'var(--border)', color: 'var(--text-muted)' }}>
              <tr>
                <th className="px-4 py-2.5 font-medium">Title &amp; Message</th>
                <th className="px-4 py-2.5 font-medium">Topic</th>
                <th className="px-4 py-2.5 font-medium">Route</th>
                <th className="px-4 py-2.5 font-medium">Sent At</th>
              </tr>
            </thead>
            <tbody className="divide-y" style={{ borderColor: 'var(--border)' }}>
              {history.length === 0 ? (
                <tr>
                  <td colSpan={4} className="px-4 py-8 text-center" style={{ color: 'var(--text-muted)' }}>
                    No broadcasts logged yet.
                  </td>
                </tr>
              ) : (
                history.map((item) => (
                  <tr key={item.id}>
                    <td className="px-4 py-3">
                      <div className="font-semibold">{item.title}</div>
                      <div className="text-[11px]" style={{ color: 'var(--text-muted)' }}>{item.body}</div>
                    </td>
                    <td className="px-4 py-3">{item.topic}</td>
                    <td className="px-4 py-3 font-mono text-[11px]">{item.route || '—'}</td>
                    <td className="px-4 py-3 tabular-nums" style={{ color: 'var(--text-muted)' }}>
                      {new Date(item.sentAt).toLocaleString()}
                    </td>
                  </tr>
                ))
              )}
            </tbody>
          </table>
        </div>
      </div>

      {confirmOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/60 p-4 backdrop-blur-sm">
          <div className="apple-card w-full max-w-md p-5 space-y-4">
            <div className="flex items-start gap-3">
              <AlertTriangle className="h-5 w-5 shrink-0 text-amber-500" />
              <div>
                <h3 className="text-sm font-semibold">Send Push Notification?</h3>
                <p className="mt-1 text-xs" style={{ color: 'var(--text-muted)' }}>
                  Immediately sends to everyone subscribed to <strong>{topic}</strong>.
                </p>
              </div>
            </div>
            <div className="rounded-xl border p-3 text-xs" style={{ backgroundColor: 'var(--input-bg)', borderColor: 'var(--border)' }}>
              <div className="font-semibold">{title}</div>
              <div className="mt-0.5" style={{ color: 'var(--text-muted)' }}>{body}</div>
            </div>
            <div className="flex justify-end gap-2">
              <button onClick={() => setConfirmOpen(false)} className="px-3.5 py-2 text-xs font-medium apple-btn-secondary">
                Cancel
              </button>
              <button
                onClick={() => void handleSend()}
                disabled={sending}
                className="px-4 py-2 text-xs font-semibold apple-btn-primary disabled:opacity-50"
              >
                {sending ? 'Sending...' : 'Confirm & Send'}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
