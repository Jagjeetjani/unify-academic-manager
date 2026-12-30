import { useEffect, useState } from 'react';
import { Code2, LayoutGrid, UploadCloud } from 'lucide-react';
import type { DayMenu, MealValue, WeeklyMessMenu } from '../types';
import { adminApi } from '../api';

const DAYS = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'] as const;
const MEALS = ['breakfast', 'lunch', 'snacks', 'dinner'] as const;

interface MessMenuEditorViewProps {
  connected: boolean;
  initial: WeeklyMessMenu;
  onPublished: (next: WeeklyMessMenu, versionNumber: string | null) => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

function readMeal(val: MealValue | undefined, hostel: 'boys' | 'girls'): string {
  if (!val) return '';
  if (typeof val === 'string') return val;
  return val[hostel] ?? '';
}

function isSplit(val: MealValue | undefined): boolean {
  return Boolean(val && typeof val === 'object');
}

export function MessMenuEditorView({
  connected,
  initial,
  onPublished,
  onToast,
}: MessMenuEditorViewProps) {
  const [menu, setMenu] = useState<WeeklyMessMenu>(initial);
  const [hostel, setHostel] = useState<'boys' | 'girls'>('boys');
  const [day, setDay] = useState<(typeof DAYS)[number]>('monday');
  const [rawMode, setRawMode] = useState(false);
  const [rawText, setRawText] = useState('');
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    setMenu(initial);
    setRawText(JSON.stringify(initial, null, 2));
  }, [initial]);

  const currentDay: DayMenu = menu.days?.[day] || {
    breakfast: '',
    lunch: '',
    snacks: '',
    dinner: '',
  };

  function updateDish(meal: (typeof MEALS)[number], nextText: string) {
    const prevVal = currentDay[meal];
    let updatedVal: MealValue;
    if (isSplit(prevVal)) {
      const obj = prevVal as { boys: string; girls: string };
      updatedVal = { ...obj, [hostel]: nextText };
    } else {
      updatedVal = nextText;
    }
    const nextMenu: WeeklyMessMenu = {
      ...menu,
      updatedAt: new Date().toISOString(),
      days: {
        ...menu.days,
        [day]: { ...currentDay, [meal]: updatedVal },
      },
    };
    setMenu(nextMenu);
    setRawText(JSON.stringify(nextMenu, null, 2));
  }

  function toggleSplit(meal: (typeof MEALS)[number]) {
    const prevVal = currentDay[meal];
    const updatedVal: MealValue = isSplit(prevVal)
      ? readMeal(prevVal, hostel)
      : { boys: typeof prevVal === 'string' ? prevVal : '', girls: typeof prevVal === 'string' ? prevVal : '' };
    const nextMenu: WeeklyMessMenu = {
      ...menu,
      days: { ...menu.days, [day]: { ...currentDay, [meal]: updatedVal } },
    };
    setMenu(nextMenu);
    setRawText(JSON.stringify(nextMenu, null, 2));
  }

  function updateTiming(meal: (typeof MEALS)[number], field: 'start' | 'end', value: string) {
    const nextMenu: WeeklyMessMenu = {
      ...menu,
      timings: {
        ...menu.timings,
        [meal]: {
          start: menu.timings?.[meal]?.start || '08:00',
          end: menu.timings?.[meal]?.end || '09:30',
          [field]: value,
        },
      },
    };
    setMenu(nextMenu);
    setRawText(JSON.stringify(nextMenu, null, 2));
  }

  async function handlePublish() {
    setSaving(true);
    try {
      const payload = rawMode ? (JSON.parse(rawText) as WeeklyMessMenu) : menu;
      payload.updatedAt = new Date().toISOString();
      const res = await adminApi.publishConfigKey('mess_menu_json', payload);
      setMenu(payload);
      setRawText(JSON.stringify(payload, null, 2));
      onPublished(payload, res.versionNumber);
      onToast(`Mess Menu published (RC v${res.versionNumber ?? '?'}).`);
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Invalid Mess Menu JSON.', 'error');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center justify-between gap-3 rounded-2xl border border-white/8 bg-[#141418] p-4">
        <div className="flex flex-wrap items-center gap-3">
          <div>
            <label className="mb-1 block text-[11px] font-medium text-zinc-500">Week Of</label>
            <input
              type="date"
              value={menu.weekOf || ''}
              onChange={(e) => {
                const next = { ...menu, weekOf: e.target.value };
                setMenu(next);
                setRawText(JSON.stringify(next, null, 2));
              }}
              className="rounded-lg border border-white/10 bg-[#0A0A0C] px-3 py-1.5 text-xs text-white focus:border-[#0A84FF] focus:outline-none"
            />
          </div>
          <div>
            <label className="mb-1 block text-[11px] font-medium text-zinc-500">Hostel View</label>
            <div className="flex rounded-lg border border-white/10 bg-[#0A0A0C] p-0.5">
              {(['boys', 'girls'] as const).map((h) => (
                <button
                  key={h}
                  onClick={() => setHostel(h)}
                  className={`rounded-md px-3 py-1 text-xs font-medium capitalize ${
                    hostel === h ? 'bg-[#0A84FF] text-white' : 'text-zinc-400 hover:text-white'
                  }`}
                >
                  {h}
                </button>
              ))}
            </div>
          </div>
        </div>

        <div className="flex items-center gap-2">
          <button
            onClick={() => {
              if (rawMode) {
                try {
                  setMenu(JSON.parse(rawText) as WeeklyMessMenu);
                } catch {
                  onToast('Fix JSON syntax errors before switching to visual view.', 'error');
                  return;
                }
              }
              setRawMode((v) => !v);
            }}
            className="inline-flex items-center gap-1.5 rounded-xl border border-white/10 bg-white/5 px-3 py-2 text-xs font-medium text-zinc-200 hover:bg-white/10"
          >
            {rawMode ? <LayoutGrid className="h-3.5 w-3.5" /> : <Code2 className="h-3.5 w-3.5" />}
            {rawMode ? 'Visual Editor' : 'Raw JSON'}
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
        <div className="space-y-4">
          <div className="flex flex-wrap gap-1.5">
            {DAYS.map((d) => (
              <button
                key={d}
                onClick={() => setDay(d)}
                className={`rounded-full px-3.5 py-1.5 text-xs font-medium capitalize transition ${
                  day === d
                    ? 'bg-white text-black'
                    : 'border border-white/8 bg-[#141418] text-zinc-300 hover:bg-white/10'
                }`}
              >
                {d.slice(0, 3)}
              </button>
            ))}
          </div>

          <div className="grid gap-3 md:grid-cols-2">
            {MEALS.map((meal) => {
              const split = isSplit(currentDay[meal]);
              const timing = menu.timings?.[meal] || { start: '', end: '' };
              return (
                <div
                  key={meal}
                  className="rounded-2xl border border-white/8 bg-[#141418] p-4"
                >
                  <div className="mb-2.5 flex flex-wrap items-center justify-between gap-2">
                    <div className="flex items-center gap-2">
                      <span className="text-sm font-semibold capitalize text-white">{meal}</span>
                      <span
                        className={`rounded-full px-2 py-0.5 text-[10px] font-medium ${
                          split
                            ? 'bg-amber-500/15 text-amber-300'
                            : 'bg-zinc-500/15 text-zinc-400'
                        }`}
                      >
                        {split ? `Split · ${hostel}` : 'Unified'}
                      </span>
                    </div>
                    <button
                      onClick={() => toggleSplit(meal)}
                      className="text-[11px] font-medium text-[#0A84FF] hover:underline"
                    >
                      {split ? 'Make Unified' : 'Split Boys/Girls'}
                    </button>
                  </div>

                  <textarea
                    rows={2}
                    value={readMeal(currentDay[meal], hostel)}
                    onChange={(e) => updateDish(meal, e.target.value)}
                    placeholder={`Enter ${meal} dishes separated by commas`}
                    className="w-full rounded-xl border border-white/10 bg-[#0A0A0C] px-3 py-2 text-xs text-white placeholder-zinc-600 focus:border-[#0A84FF] focus:outline-none"
                  />

                  <div className="mt-2.5 flex items-center gap-2 text-[11px] text-zinc-400">
                    <span>Timing:</span>
                    <input
                      type="time"
                      value={timing.start}
                      onChange={(e) => updateTiming(meal, 'start', e.target.value)}
                      className="rounded-lg border border-white/10 bg-[#0A0A0C] px-2 py-1 text-xs text-white"
                    />
                    <span>–</span>
                    <input
                      type="time"
                      value={timing.end}
                      onChange={(e) => updateTiming(meal, 'end', e.target.value)}
                      className="rounded-lg border border-white/10 bg-[#0A0A0C] px-2 py-1 text-xs text-white"
                    />
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      )}
    </div>
  );
}
