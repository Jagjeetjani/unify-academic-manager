import { useEffect, useState } from 'react';
import { Code2, LayoutGrid, Plus, Pencil, Trash2, Search, UploadCloud } from 'lucide-react';
import type { CampusContact, CampusContactsDoc } from '../types';
import { adminApi } from '../api';

const CATEGORIES = [
  'emergency',
  'hostel_transport',
  'exams_portals',
  'academics_admin',
  'support_campus',
];

const EMPTY_CONTACT: CampusContact = {
  id: '',
  title: '',
  shortLabel: '',
  category: 'support_campus',
  phones: [],
  emails: [],
  location: '',
  hours: '',
  notes: '',
  tags: [],
};

interface ContactsEditorViewProps {
  connected: boolean;
  initial: CampusContactsDoc;
  onPublished: (next: CampusContactsDoc, versionNumber: string | null) => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

export function ContactsEditorView({
  connected,
  initial,
  onPublished,
  onToast,
}: ContactsEditorViewProps) {
  const [doc, setDoc] = useState<CampusContactsDoc>(initial);
  const [query, setQuery] = useState('');
  const [rawMode, setRawMode] = useState(false);
  const [rawText, setRawText] = useState('');
  const [editing, setEditing] = useState<{ index: number | null; item: CampusContact } | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    setDoc(initial);
    setRawText(JSON.stringify(initial, null, 2));
  }, [initial]);

  const contacts = doc.contacts || [];
  const filtered = contacts.filter((c) => {
    const q = query.trim().toLowerCase();
    if (!q) return true;
    return [c.title, c.category, c.location || '', ...(c.phones || []), ...(c.emails || [])]
      .join(' ')
      .toLowerCase()
      .includes(q);
  });

  function saveModal() {
    if (!editing) return;
    const item = {
      ...editing.item,
      id: editing.item.id.trim() || `contact_${Date.now()}`,
      title: editing.item.title.trim(),
    };
    if (!item.title) {
      onToast('Contact title is required.', 'error');
      return;
    }
    const nextList = [...contacts];
    if (editing.index === null) {
      nextList.push(item);
    } else {
      nextList[editing.index] = item;
    }
    const nextDoc = { ...doc, contacts: nextList };
    setDoc(nextDoc);
    setRawText(JSON.stringify(nextDoc, null, 2));
    setEditing(null);
  }

  function removeContact(idx: number) {
    const nextList = contacts.filter((_, i) => i !== idx);
    const nextDoc = { ...doc, contacts: nextList };
    setDoc(nextDoc);
    setRawText(JSON.stringify(nextDoc, null, 2));
  }

  async function handlePublish() {
    setSaving(true);
    try {
      const payload = rawMode ? (JSON.parse(rawText) as CampusContactsDoc) : doc;
      const res = await adminApi.publishConfigKey('campus_contacts_json', payload);
      setDoc(payload);
      setRawText(JSON.stringify(payload, null, 2));
      onPublished(payload, res.versionNumber);
      onToast(`Campus Contacts published (RC v${res.versionNumber ?? '?'}).`);
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Invalid Contacts JSON.', 'error');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-white/8 bg-[#141418] p-4">
        <div className="relative flex-1 min-w-[200px] max-w-sm">
          <Search className="pointer-events-none absolute left-3 top-2.5 h-4 w-4 text-zinc-500" />
          <input
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="Search contacts..."
            className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] py-2 pl-9 pr-3 text-xs text-white placeholder-zinc-500 focus:border-[#0A84FF] focus:outline-none"
          />
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <button
            onClick={() => setEditing({ index: null, item: { ...EMPTY_CONTACT } })}
            className="inline-flex items-center gap-1.5 rounded-xl border border-white/10 bg-white/5 px-3 py-2 text-xs font-medium text-white hover:bg-white/10"
          >
            <Plus className="h-3.5 w-3.5" /> Add Contact
          </button>
          <button
            onClick={() => {
              if (rawMode) {
                try {
                  setDoc(JSON.parse(rawText) as CampusContactsDoc);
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

      {rawMode ? (
        <textarea
          value={rawText}
          onChange={(e) => setRawText(e.target.value)}
          rows={22}
          spellCheck={false}
          className="w-full rounded-2xl border border-white/10 bg-[#141418] p-4 font-mono text-xs text-emerald-200 focus:border-[#0A84FF] focus:outline-none"
        />
      ) : (
        <div className="grid gap-3 md:grid-cols-2">
          {filtered.map((c) => {
            const idx = contacts.indexOf(c);
            return (
              <div
                key={c.id + idx}
                className="flex flex-col justify-between rounded-2xl border border-white/8 bg-[#141418] p-4"
              >
                <div>
                  <div className="flex items-start justify-between gap-2">
                    <div className="min-w-0">
                      <div className="truncate text-sm font-semibold text-white">{c.title}</div>
                      <span className="mt-1 inline-block rounded-full bg-white/6 px-2 py-0.5 text-[10px] text-zinc-300">
                        {c.category}
                      </span>
                    </div>
                    <div className="flex shrink-0 gap-1">
                      <button
                        onClick={() => setEditing({ index: idx, item: { ...c } })}
                        className="rounded-lg p-1.5 text-zinc-400 hover:bg-white/10 hover:text-white"
                      >
                        <Pencil className="h-3.5 w-3.5" />
                      </button>
                      <button
                        onClick={() => removeContact(idx)}
                        className="rounded-lg p-1.5 text-zinc-400 hover:bg-red-500/15 hover:text-red-300"
                      >
                        <Trash2 className="h-3.5 w-3.5" />
                      </button>
                    </div>
                  </div>
                  {(c.phones || []).length > 0 && (
                    <p className="mt-2 text-xs text-zinc-300">{c.phones.join(' · ')}</p>
                  )}
                  {(c.emails || []).length > 0 && (
                    <p className="mt-1 truncate text-xs text-sky-300">{c.emails.join(' · ')}</p>
                  )}
                  {c.location && <p className="mt-1 text-[11px] text-zinc-500">{c.location}</p>}
                </div>
              </div>
            );
          })}
        </div>
      )}

      {editing && (
        <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4 backdrop-blur-sm">
          <div className="w-full max-w-lg space-y-3 rounded-2xl border border-white/10 bg-[#141418] p-5">
            <h3 className="text-sm font-semibold text-white">
              {editing.index === null ? 'Add Contact' : 'Edit Contact'}
            </h3>
            <div className="grid gap-3 sm:grid-cols-2">
              <input
                value={editing.item.id}
                onChange={(e) => setEditing({ ...editing, item: { ...editing.item, id: e.target.value } })}
                placeholder="id (e.g. exam_desk)"
                className="rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
              />
              <select
                value={editing.item.category}
                onChange={(e) =>
                  setEditing({ ...editing, item: { ...editing.item, category: e.target.value } })
                }
                className="rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
              >
                {CATEGORIES.map((cat) => (
                  <option key={cat} value={cat}>
                    {cat}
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
            <input
              value={(editing.item.phones || []).join(', ')}
              onChange={(e) =>
                setEditing({
                  ...editing,
                  item: {
                    ...editing.item,
                    phones: e.target.value.split(',').map((s) => s.trim()).filter(Boolean),
                  },
                })
              }
              placeholder="Phones (comma-separated)"
              className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
            />
            <input
              value={(editing.item.emails || []).join(', ')}
              onChange={(e) =>
                setEditing({
                  ...editing,
                  item: {
                    ...editing.item,
                    emails: e.target.value.split(',').map((s) => s.trim()).filter(Boolean),
                  },
                })
              }
              placeholder="Emails (comma-separated)"
              className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
            />
            <div className="grid gap-3 sm:grid-cols-2">
              <input
                value={editing.item.location || ''}
                onChange={(e) =>
                  setEditing({ ...editing, item: { ...editing.item, location: e.target.value } })
                }
                placeholder="Location"
                className="rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
              />
              <input
                value={editing.item.hours || ''}
                onChange={(e) =>
                  setEditing({ ...editing, item: { ...editing.item, hours: e.target.value } })
                }
                placeholder="Hours (e.g. 24×7)"
                className="rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
              />
            </div>
            <textarea
              rows={2}
              value={editing.item.notes || ''}
              onChange={(e) =>
                setEditing({ ...editing, item: { ...editing.item, notes: e.target.value } })
              }
              placeholder="Notes"
              className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white"
            />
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
                Save Contact
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
}
