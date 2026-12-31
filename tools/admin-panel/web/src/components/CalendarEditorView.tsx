import { useEffect, useState } from 'react';
import { Code2, LayoutGrid, Plus, Pencil, Trash2, Search, UploadCloud } from 'lucide-react';
import type {
  AcademicCalendarDoc,
  AcademicCalendarEvent,
  AcademicCalendarEventType,
} from '../types';
import { adminApi } from '../api';

const EVENT_TYPES: Array<{ value: AcademicCalendarEventType; label: string; badge: string }> = [
  { value: 'holiday', label: 'Holiday', badge: 'bg-emerald-500/15 text-emerald-300' },
  { value: 'exam', label: 'Exam', badge: 'bg-amber-500/15 text-amber-300' },
  { value: 'working_saturday', label: 'Working Sat', badge: 'bg-[#0A84FF]/15 text-sky-300' },
  { value: 'event', label: 'Event', badge: 'bg-zinc-500/15 text-zinc-300' },
];

const WEEKDAYS = [
  { value: 1, label: 'Monday' },
  { value: 2, label: 'Tuesday' },
  { value: 3, label: 'Wednesday' },
  { value: 4, label: 'Thursday' },
  { value: 5, label: 'Friday' },
];

const EMPTY_EVENT: AcademicCalendarEvent = {
  id: '',
  date: '2027-01-26',
  title: '',
  type: 'holiday',
};

interface CalendarEditorViewProps {
  connected: boolean;
  initial: AcademicCalendarDoc;
  onPublished: (next: AcademicCalendarDoc, versionNumber: string | null) => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

export function CalendarEditorView({
  connected,
  initial,
  onPublished,
  onToast,
}: CalendarEditorViewProps) {
  const [doc, setDoc] = useState<AcademicCalendarDoc>(initial);
  const [query, setQuery] = useState('');
  const [typeFilter, setTypeFilter] = useState<'all' | AcademicCalendarEventType>('all');
  const [rawMode, setRawMode] = useState(false);
  const [rawText, setRawText] = useState('');
  const [editing, setEditing] = useState<{ index: number | null; item: AcademicCalendarEvent } | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    setDoc(initial);
    setRawText(JSON.stringify(initial, null, 2));
  }, [initial]);

  const events = [...(doc.events || [])].sort((a, b) => a.date.localeCompare(b.date));
  const filtered = events.filter((ev) => {
    if (typeFilter !== 'all' && ev.type !== typeFilter) return false;
    const q = query.trim().toLowerCase();
    if (!q) return true;
    return [ev.id, ev.title, ev.date, ev.endDate || '', ev.type].join(' ').toLowerCase().includes(q);
  });

  function badgeClass(type: AcademicCalendarEventType) {
    return EVENT_TYPES.find((t) => t.value === type)?.badge || 'bg-zinc-500/15 text-zinc-300';
  }

  function typeLabel(type: AcademicCalendarEventType) {
    return EVENT_TYPES.find((t) => t.value === type)?.label || type;
  }

  function weekdayName(wd?: number) {
    return WEEKDAYS.find((w) => w.value === wd)?.label || '';
  }

  function syncDoc(nextDoc: AcademicCalendarDoc) {
    const sorted = {
      ...nextDoc,
      events: [...nextDoc.events].sort((a, b) => a.date.localeCompare(b.date)),
    };
    setDoc(sorted);
    setRawText(JSON.stringify(sorted, null, 2));
  }

  function saveModal() {
    if (!editing) return;
    const raw = editing.item;
    const id = raw.id.trim() || `ev-${Date.now()}`;
    const title = raw.title.trim();
    const date = raw.date.trim();
    if (!title) {
      onToast('Event title is required.', 'error');
      return;
    }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) {
      onToast('Valid YYYY-MM-DD start date is required.', 'error');
      return;
    }
    const cleaned: AcademicCalendarEvent = {
      id,
      date,
      title,
      type: raw.type,
    };
    if (raw.endDate && raw.endDate.trim()) {
      if (raw.endDate.trim() < date) {
        onToast('End date cannot be before start date.', 'error');
        return;
      }
      cleaned.endDate = raw.endDate.trim();
    }
    if (raw.type === 'working_saturday') {
      const fw = Number(raw.followsWeekday || 1);
      if (!Number.isInteger(fw) || fw < 1 || fw > 5) {
        onToast('Select weekday (Monday–Friday) for Working Saturday.', 'error');
        return;
      }
      cleaned.followsWeekday = fw;
    }

    const nextList = [...(doc.events || [])];
    if (editing.index === null) {
      nextList.push(cleaned);
    } else {
      nextList[editing.index] = cleaned;
    }
    syncDoc({
      ...doc,
      updatedAt: new Date().toISOString().slice(0, 10),
      events: nextList,
    });
    setEditing(null);
  }

  function removeEvent(ev: AcademicCalendarEvent) {
    const nextList = (doc.events || []).filter((item) => item !== ev);
    syncDoc({
      ...doc,
      updatedAt: new Date().toISOString().slice(0, 10),
      events: nextList,
    });
  }

  async function handlePublish() {
    setSaving(true);
    try {
      const parsed = rawMode
        ? (JSON.parse(rawText) as AcademicCalendarDoc)
        : {
            ...doc,
            updatedAt: new Date().toISOString().slice(0, 10),
            events: [...(doc.events || [])].sort((a, b) => a.date.localeCompare(b.date)),
          };
      const res = await adminApi.publishConfigKey('academic_calendar_json', parsed);
      syncDoc(parsed);
      onPublished(parsed, res.versionNumber);
      onToast(`Academic Calendar published (RC v${res.versionNumber ?? '?'}).`);
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Invalid Academic Calendar JSON.', 'error');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="space-y-4">
      <div className="rounded-2xl border border-white/8 bg-[#141418] p-4 space-y-3">
        <div className="grid gap-3 sm:grid-cols-3">
          <input
            value={doc.semester || ''}
            onChange={(e) => syncDoc({ ...doc, semester: e.target.value })}
            placeholder="Semester (e.g. Even Semester 2027)"
            className="rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white placeholder-zinc-500 focus:border-[#0A84FF] focus:outline-none"
          />
          <input
            value={doc.session || ''}
            onChange={(e) => syncDoc({ ...doc, session: e.target.value })}
            placeholder="Session (e.g. 2026-27)"
            className="rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white placeholder-zinc-500 focus:border-[#0A84FF] focus:outline-none"
          />
          <input
            type="date"
            value={doc.updatedAt || ''}
            onChange={(e) => syncDoc({ ...doc, updatedAt: e.target.value })}
            onClick={(e) => (e.currentTarget as HTMLInputElement & { showPicker?: () => void }).showPicker?.()}
            style={{ colorScheme: 'dark' }}
            className="cursor-pointer rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white focus:border-[#0A84FF] focus:outline-none"
          />
        </div>

        <div className="flex flex-wrap items-center justify-between gap-3">
          <div className="flex flex-1 flex-wrap items-center gap-2 min-w-[240px]">
            <div className="relative flex-1 min-w-[180px] max-w-xs">
              <Search className="pointer-events-none absolute left-3 top-2.5 h-4 w-4 text-zinc-500" />
              <input
                value={query}
                onChange={(e) => setQuery(e.target.value)}
                placeholder="Search events..."
                className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] py-2 pl-9 pr-3 text-xs text-white placeholder-zinc-500 focus:border-[#0A84FF] focus:outline-none"
              />
            </div>
            <select
              value={typeFilter}
              onChange={(e) => setTypeFilter(e.target.value as 'all' | AcademicCalendarEventType)}
              className="rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white focus:border-[#0A84FF] focus:outline-none"
            >
              <option value="all">All Types ({events.length})</option>
              {EVENT_TYPES.map((t) => (
                <option key={t.value} value={t.value}>
                  {t.label}
                </option>
              ))}
            </select>
          </div>

          <div className="flex flex-wrap items-center gap-2">
            <button
              onClick={() => setEditing({ index: null, item: { ...EMPTY_EVENT } })}
              className="inline-flex items-center gap-1.5 rounded-xl border border-white/10 bg-white/5 px-3 py-2 text-xs font-medium text-white hover:bg-white/10"
            >
              <Plus className="h-3.5 w-3.5" /> Add Event
            </button>
            <button
              onClick={() => {
                if (rawMode) {
                  try {
                    setDoc(JSON.parse(rawText) as AcademicCalendarDoc);
                  } catch {
                    onToast('Fix JSON syntax errors first.', 'error');
                    return;
                  }
                }
                setRawMode((v) => !v);
              }}
              className="inline-flex items-center gap-1.5 rounded-xl border border-white/10 bg-white/5 px-3 py-2 text-xs font-medium text-zinc-200 hover:bg-white/10"
            >
              {rawMode ? <LayoutGrid className="h-3.5 w-3.5" /> : <Code2 className="h-3.5 w-3.5" />}
              {rawMode ? 'List View' : 'Raw JSON'}
            </button>
            <button
              disabled={!connected || saving}
              onClick={handlePublish}
              className="inline-flex items-center gap-1.5 rounded-xl bg-[#0A84FF] px-4 py-2 text-xs font-semibold text-white hover:bg-[#0070e0] disabled:opacity-40"
            >
              <UploadCloud className="h-4 w-4" /> {saving ? 'Publishing...' : 'Validate & Publish'}
            </button>
          </div>
        </div>
      </div>

      {rawMode ? (
        <textarea
          value={rawText}
          onChange={(e) => setRawText(e.target.value)}
          rows={24}
          spellCheck={false}
          className="w-full rounded-2xl border border-white/10 bg-[#141418] p-4 font-mono text-xs text-emerald-200 focus:border-[#0A84FF] focus:outline-none"
        />
      ) : (
        <div className="space-y-2.5">
          {filtered.length === 0 ? (
            <div className="rounded-2xl border border-white/8 bg-[#141418] p-8 text-center text-xs text-zinc-500">
              No calendar events match the current filter.
            </div>
          ) : (
            filtered.map((ev) => {
              const rawIdx = (doc.events || []).indexOf(ev);
              return (
                <div
                  key={ev.id}
                  className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-white/8 bg-[#141418] px-4 py-3"
                >
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <span className="font-mono text-xs text-zinc-300">
                        {ev.date}
                        {ev.endDate ? ` → ${ev.endDate}` : ''}
                      </span>
                      <span className={`rounded-full px-2 py-0.5 text-[10px] font-medium ${badgeClass(ev.type)}`}>
                        {typeLabel(ev.type)}
                      </span>
                      {ev.type === 'working_saturday' && ev.followsWeekday && (
                        <span className="rounded-full bg-sky-500/10 px-2 py-0.5 text-[10px] text-sky-300">
                          Follows {weekdayName(ev.followsWeekday)}
                        </span>
                      )}
                    </div>
                    <div className="mt-1 truncate text-sm font-semibold text-white">{ev.title}</div>
                    <div className="mt-0.5 font-mono text-[10px] text-zinc-500">{ev.id}</div>
                  </div>
                  <div className="flex shrink-0 gap-1">
                    <button
                      onClick={() => setEditing({ index: rawIdx, item: { ...ev } })}
                      className="rounded-lg p-1.5 text-zinc-400 hover:bg-white/10 hover:text-white"
                    >
                      <Pencil className="h-3.5 w-3.5" />
                    </button>
                    <button
                      onClick={() => removeEvent(ev)}
                      className="rounded-lg p-1.5 text-zinc-400 hover:bg-red-500/15 hover:text-red-300"
                    >
                      <Trash2 className="h-3.5 w-3.5" />
                    </button>
                  </div>
                </div>
              );
            })
          )}
        </div>
      )}

      {editing && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
          <div className="w-full max-w-lg space-y-3 rounded-2xl border border-white/10 bg-[#141418] p-5">
            <h3 className="text-sm font-semibold text-white">
              {editing.index === null ? 'Add Calendar Event' : 'Edit Calendar Event'}
            </h3>
            <div className="grid gap-3 sm:grid-cols-2">
              <input
                value={editing.item.id}
                onChange={(e) => setEditing({ ...editing, item: { ...editing.item, id: e.target.value } })}
                placeholder="id (e.g. hol-republic)"
                className="rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
              />
              <select
                value={editing.item.type}
                onChange={(e) => {
                  const nextType = e.target.value as AcademicCalendarEventType;
                  setEditing({
                    ...editing,
                    item: {
                      ...editing.item,
                      type: nextType,
                      followsWeekday: nextType === 'working_saturday' ? editing.item.followsWeekday || 1 : undefined,
                    },
                  });
                }}
                className="rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
              >
                {EVENT_TYPES.map((t) => (
                  <option key={t.value} value={t.value}>
                    {t.label}
                  </option>
                ))}
              </select>
            </div>
            <input
              value={editing.item.title}
              onChange={(e) => setEditing({ ...editing, item: { ...editing.item, title: e.target.value } })}
              placeholder="Title"
              className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
            />
            <div className="grid gap-3 sm:grid-cols-2">
              <label className="space-y-1 text-[11px] text-zinc-400">
                <span>Start Date</span>
                <input
                  type="date"
                  value={editing.item.date}
                  onChange={(e) => setEditing({ ...editing, item: { ...editing.item, date: e.target.value } })}
                  onClick={(e) => (e.currentTarget as HTMLInputElement & { showPicker?: () => void }).showPicker?.()}
                  style={{ colorScheme: 'dark' }}
                  className="w-full cursor-pointer rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
                />
              </label>
              <label className="space-y-1 text-[11px] text-zinc-400">
                <span>End Date (optional)</span>
                <input
                  type="date"
                  value={editing.item.endDate || ''}
                  onChange={(e) =>
                    setEditing({
                      ...editing,
                      item: { ...editing.item, endDate: e.target.value || undefined },
                    })
                  }
                  onClick={(e) => (e.currentTarget as HTMLInputElement & { showPicker?: () => void }).showPicker?.()}
                  style={{ colorScheme: 'dark' }}
                  className="w-full cursor-pointer rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
                />
              </label>
            </div>
            {editing.item.type === 'working_saturday' && (
              <label className="block space-y-1 text-[11px] text-zinc-400">
                <span>Follows Weekday Timetable</span>
                <select
                  value={editing.item.followsWeekday || 1}
                  onChange={(e) =>
                    setEditing({
                      ...editing,
                      item: { ...editing.item, followsWeekday: Number(e.target.value) },
                    })
                  }
                  className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
                >
                  {WEEKDAYS.map((w) => (
                    <option key={w.value} value={w.value}>
                      {w.label}
                    </option>
                  ))}
                </select>
              </label>
            )}
            <div className="flex justify-end gap-2 pt-2">
              <button
                onClick={() => setEditing(null)}
                className="rounded-lg border border-white/10 px-3.5 py-2 text-xs text-zinc-300"
              >
                Cancel
              </button>
              <button
                onClick={saveModal}
                className="rounded-lg bg-[#0A84FF] px-4 py-2 text-xs font-semibold text-white"
              >
                Save Event
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
