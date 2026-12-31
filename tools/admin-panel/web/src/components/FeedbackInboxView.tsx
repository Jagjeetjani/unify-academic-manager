import { useCallback, useEffect, useState } from 'react';
import { CheckCircle2, RotateCcw, RefreshCw } from 'lucide-react';
import { adminApi } from '../api';
import type { FeedbackItem } from '../types';

interface FeedbackInboxViewProps {
  connected: boolean;
  onUpdated: () => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

const STATUS_FILTERS = ['all', 'open', 'resolved'] as const;
const CATEGORY_FILTERS = ['all', 'bug', 'mess', 'feature', 'other'] as const;

export function FeedbackInboxView({
  connected,
  onUpdated,
  onToast,
}: FeedbackInboxViewProps) {
  const [items, setItems] = useState<FeedbackItem[]>([]);
  const [statusFilter, setStatusFilter] = useState<(typeof STATUS_FILTERS)[number]>('all');
  const [catFilter, setCatFilter] = useState<(typeof CATEGORY_FILTERS)[number]>('all');
  const [loading, setLoading] = useState(false);

  const load = useCallback(async () => {
    if (!connected) return;
    setLoading(true);
    try {
      const res = await adminApi.getFeedback();
      setItems(res.items);
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Unable to load feedback.', 'error');
    } finally {
      setLoading(false);
    }
  }, [connected, onToast]);

  useEffect(() => {
    void load();
  }, [load]);

  async function toggleStatus(item: FeedbackItem) {
    const nextStatus = item.status === 'open' ? 'resolved' : 'open';
    try {
      await adminApi.updateFeedbackStatus(item.id, nextStatus);
      setItems((prev) =>
        prev.map((it) => (it.id === item.id ? { ...it, status: nextStatus } : it)),
      );
      onToast(`Marked as ${nextStatus}.`);
      onUpdated();
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Update failed.', 'error');
    }
  }

  const filtered = items.filter((it) => {
    if (statusFilter !== 'all' && it.status !== statusFilter) return false;
    if (catFilter !== 'all' && it.category !== catFilter) return false;
    return true;
  });

  function catBadge(cat: string) {
    switch (cat) {
      case 'bug':
        return 'bg-red-500/15 text-red-600 dark:text-red-400';
      case 'mess':
        return 'bg-amber-500/15 text-amber-700 dark:text-amber-400';
      case 'feature':
        return 'bg-blue-500/15 text-blue-600 dark:text-blue-400';
      default:
        return 'bg-zinc-500/15 text-zinc-600 dark:text-zinc-300';
    }
  }

  return (
    <div className="space-y-4">
      <div className="apple-card flex flex-wrap items-center justify-between gap-3 p-4">
        <div className="flex flex-wrap items-center gap-2">
          {STATUS_FILTERS.map((s) => (
            <button
              key={s}
              onClick={() => setStatusFilter(s)}
              className="rounded-full px-3 py-1 text-xs font-medium capitalize transition"
              style={{
                backgroundColor: statusFilter === s ? 'var(--accent)' : 'var(--pill-bg)',
                color: statusFilter === s ? '#ffffff' : 'var(--text-muted)',
              }}
            >
              {s}
            </button>
          ))}
          <select
            value={catFilter}
            onChange={(e) => setCatFilter(e.target.value as (typeof CATEGORY_FILTERS)[number])}
            className="apple-input px-2.5 py-1 text-xs capitalize"
          >
            {CATEGORY_FILTERS.map((c) => (
              <option key={c} value={c}>
                {c === 'all' ? 'All Categories' : c}
              </option>
            ))}
          </select>
        </div>

        <button
          onClick={() => void load()}
          disabled={!connected || loading}
          className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium apple-btn-secondary disabled:opacity-40"
        >
          <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
          Refresh
        </button>
      </div>

      {!connected ? (
        <div className="apple-card p-8 text-center text-xs" style={{ color: 'var(--text-muted)' }}>
          Connect Firebase Admin credentials to view student feedback.
        </div>
      ) : filtered.length === 0 ? (
        <div className="apple-card p-8 text-center text-xs" style={{ color: 'var(--text-muted)' }}>
          No feedback items match these filters.
        </div>
      ) : (
        <div className="space-y-2.5">
          {filtered.map((item) => (
            <div key={item.id} className="apple-card p-4">
              <div className="flex flex-wrap items-start justify-between gap-3">
                <div className="min-w-0 flex-1 space-y-1.5">
                  <div className="flex flex-wrap items-center gap-2">
                    <span className={`rounded-full px-2 py-0.5 text-[10.5px] font-semibold capitalize ${catBadge(item.category)}`}>
                      {item.category}
                    </span>
                    <span
                      className={`rounded-full px-2 py-0.5 text-[10.5px] font-medium ${
                        item.status === 'resolved'
                          ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                          : 'bg-amber-500/15 text-amber-700 dark:text-amber-400'
                      }`}
                    >
                      {item.status}
                    </span>
                    <span className="text-[11px] uppercase" style={{ color: 'var(--text-subtle)' }}>
                      {item.platform} · v{item.appVersion}
                    </span>
                  </div>
                  <p className="text-[13.5px] leading-relaxed">{item.message}</p>
                  <div className="text-[11px]" style={{ color: 'var(--text-subtle)' }}>
                    {item.createdAt ? new Date(item.createdAt).toLocaleString() : '—'}
                  </div>
                </div>

                <button
                  onClick={() => void toggleStatus(item)}
                  className="inline-flex shrink-0 items-center gap-1.5 px-3 py-1.5 text-xs font-medium apple-btn-secondary"
                >
                  {item.status === 'open' ? (
                    <>
                      <CheckCircle2 className="h-3.5 w-3.5 text-emerald-500" />
                      Mark Resolved
                    </>
                  ) : (
                    <>
                      <RotateCcw className="h-3.5 w-3.5" />
                      Reopen
                    </>
                  )}
                </button>
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}
