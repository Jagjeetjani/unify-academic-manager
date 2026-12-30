import { useState } from 'react';
import { Bell, Send, Clock, AlertTriangle } from 'lucide-react';
import { ALLOWLISTED_ROUTES, type BroadcastEntry } from '../types';
import { adminApi } from '../api';

const TOPICS = [
  { id: 'all_users', label: 'All Users' },
  { id: 'hostel_boys', label: 'Boys Hostel' },
  { id: 'hostel_girls', label: 'Girls Hostel' },
  { id: 'day_scholars', label: 'Day Scholars' },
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
    <div className="grid gap-6 xl:grid-cols-12">
      <div className="space-y-5 rounded-2xl border border-white/8 bg-[#141418] p-5 xl:col-span-7">
        <div>
          <label className="mb-2 block text-xs font-semibold uppercase tracking-wider text-zinc-400">
            Audience Topic
          </label>
          <div className="flex flex-wrap gap-2">
            {TOPICS.map((t) => {
              const active = topic === t.id;
              return (
                <button
                  key={t.id}
                  onClick={() => setTopic(t.id)}
                  className={`rounded-full px-3.5 py-1.5 text-xs font-medium transition ${
                    active
                      ? 'bg-[#0A84FF] text-white'
                      : 'border border-white/10 bg-[#0A0A0C] text-zinc-300 hover:bg-white/5'
                  }`}
                >
                  {t.label}
                </button>
              );
            })}
          </div>
        </div>

        <div>
          <div className="mb-1.5 flex items-center justify-between">
            <label className="text-xs font-medium text-zinc-400">Notification Title</label>
            <span className="text-[11px] text-zinc-500">{title.length}/80</span>
          </div>
          <input
            value={title}
            maxLength={80}
            onChange={(e) => setTitle(e.target.value)}
            placeholder="e.g. Exam Seating Notice Updated"
            className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3.5 py-2.5 text-sm text-white placeholder-zinc-600 focus:border-[#0A84FF] focus:outline-none"
          />
        </div>

        <div>
          <div className="mb-1.5 flex items-center justify-between">
            <label className="text-xs font-medium text-zinc-400">Message Body</label>
            <span className="text-[11px] text-zinc-500">{body.length}/240</span>
          </div>
          <textarea
            value={body}
            maxLength={240}
            rows={3}
            onChange={(e) => setBody(e.target.value)}
            placeholder="Short, clear announcement shown on the lock screen."
            className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3.5 py-2.5 text-sm text-white placeholder-zinc-600 focus:border-[#0A84FF] focus:outline-none"
          />
        </div>

        <div>
          <label className="mb-1.5 block text-xs font-medium text-zinc-400">
            Deep-Link Route on Tap
          </label>
          <select
            value={route}
            onChange={(e) => setRoute(e.target.value)}
            className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3.5 py-2.5 text-sm text-white focus:border-[#0A84FF] focus:outline-none"
          >
            {ALLOWLISTED_ROUTES.map((r) => (
              <option key={r.value || 'none'} value={r.value}>
                {r.label}
              </option>
            ))}
          </select>
        </div>

        <button
          disabled={!canSend}
          onClick={() => setConfirmOpen(true)}
          className="inline-flex items-center gap-2 rounded-xl bg-[#0A84FF] px-4 py-2.5 text-sm font-semibold text-white transition hover:bg-[#0070e0] disabled:cursor-not-allowed disabled:opacity-40"
        >
          <Send className="h-4 w-4" /> Send Broadcast to {topicLabel}
        </button>
      </div>

      <div className="space-y-5 xl:col-span-5">
        <div className="rounded-2xl border border-white/8 bg-[#141418] p-5">
          <div className="mb-3 text-xs font-semibold uppercase tracking-wider text-zinc-400">
            Live Mobile Preview
          </div>
          <div className="rounded-2xl border border-white/10 bg-[#0A0A0C] p-3.5">
            <div className="flex items-center justify-between text-[11px] text-zinc-500">
              <span className="inline-flex items-center gap-1.5 font-medium text-zinc-300">
                <Bell className="h-3.5 w-3.5 text-[#0A84FF]" /> Unify
              </span>
              <span>now</span>
            </div>
            <div className="mt-1.5 text-sm font-semibold text-white">
              {title.trim() || 'Notification Title'}
            </div>
            <p className="mt-0.5 text-xs leading-relaxed text-zinc-400">
              {body.trim() || 'Your broadcast message preview appears here.'}
            </p>
            <div className="mt-2.5 flex items-center gap-2 text-[10px] text-zinc-500">
              <span className="rounded-full bg-white/5 px-2 py-0.5 text-zinc-300">{topic}</span>
              {route && <span className="rounded-full bg-[#0A84FF]/15 px-2 py-0.5 text-sky-300">{route}</span>}
            </div>
          </div>
        </div>

        <div className="rounded-2xl border border-white/8 bg-[#141418] p-5">
          <div className="mb-3 flex items-center justify-between">
            <h3 className="text-xs font-semibold uppercase tracking-wider text-zinc-400">
              Recent Broadcasts
            </h3>
            <span className="text-[11px] text-zinc-500">{history.length} logged</span>
          </div>
          {history.length === 0 ? (
            <p className="text-xs text-zinc-500">No broadcasts sent from this panel yet.</p>
          ) : (
            <div className="max-h-72 space-y-2.5 overflow-y-auto pr-1">
              {history.map((item) => (
                <div
                  key={item.id}
                  className="rounded-xl border border-white/6 bg-[#0A0A0C] p-3"
                >
                  <div className="flex items-center justify-between gap-2">
                    <span className="truncate text-xs font-semibold text-white">{item.title}</span>
                    <span className="shrink-0 rounded-full bg-[#0A84FF]/15 px-2 py-0.5 text-[10px] text-sky-300">
                      {item.topic}
                    </span>
                  </div>
                  <p className="mt-1 text-[11px] text-zinc-400">{item.body}</p>
                  <div className="mt-1.5 flex items-center gap-1 text-[10px] text-zinc-500">
                    <Clock className="h-3 w-3" />
                    {new Date(item.sentAt).toLocaleString()}
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>
      </div>

      {confirmOpen && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
          <div className="w-full max-w-md rounded-2xl border border-white/10 bg-[#141418] p-5">
            <div className="flex items-start gap-3">
              <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl bg-amber-500/15 text-amber-400">
                <AlertTriangle className="h-5 w-5" />
              </div>
              <div>
                <h3 className="text-sm font-semibold text-white">Send Push Notification?</h3>
                <p className="mt-1 text-xs text-zinc-400">
                  This sends immediately to every device subscribed to{' '}
                  <strong className="text-white">{topic}</strong> ({topicLabel}).
                </p>
              </div>
            </div>
            <div className="mt-4 rounded-xl border border-white/8 bg-[#0A0A0C] p-3 text-xs">
              <div className="font-semibold text-white">{title}</div>
              <div className="mt-0.5 text-zinc-400">{body}</div>
            </div>
            <div className="mt-5 flex justify-end gap-2">
              <button
                onClick={() => setConfirmOpen(false)}
                className="rounded-lg border border-white/10 px-3.5 py-2 text-xs font-medium text-zinc-300 hover:bg-white/5"
              >
                Cancel
              </button>
              <button
                onClick={handleSend}
                disabled={sending}
                className="rounded-lg bg-[#0A84FF] px-4 py-2 text-xs font-semibold text-white hover:bg-[#0070e0] disabled:opacity-50"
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
