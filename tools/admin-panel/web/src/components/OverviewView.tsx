import {
  BellRing,
  Megaphone,
  UtensilsCrossed,
  Contact,
  CalendarDays,
  ShieldCheck,
  History,
  ArrowUpRight,
} from 'lucide-react';
import type { NavSection, StatusResponse } from '../types';

interface OverviewViewProps {
  status: StatusResponse | null;
  onNavigate: (section: NavSection) => void;
}

export function OverviewView({ status, onNavigate }: OverviewViewProps) {
  const s = status?.summary;
  const connected = Boolean(status?.connected);

  const cards = [
    {
      label: 'Remote Config Version',
      value: status?.versionNumber ? `v${status.versionNumber}` : '—',
      sub: status?.updateTime
        ? new Date(status.updateTime).toLocaleString()
        : connected
          ? 'Live template loaded'
          : 'Connect service account key',
      pill: connected ? 'Live' : 'Offline',
      tone: connected
        ? 'bg-emerald-500/15 text-emerald-300'
        : 'bg-amber-500/15 text-amber-300',
    },
    {
      label: 'Home Banner',
      value: s?.bannerActive ? s.bannerTitle || 'Active' : 'Inactive',
      sub: s?.bannerActive ? 'Visible on Home screen' : 'No banner published',
      pill: s?.bannerActive ? 'Active' : 'Hidden',
      tone: s?.bannerActive
        ? 'bg-[#0A84FF]/15 text-sky-300'
        : 'bg-zinc-500/15 text-zinc-400',
    },
    {
      label: 'Latest App Version',
      value: s ? `v${s.latestVersion}` : '—',
      sub: s ? `Min supported: v${s.minSupportedVersion}` : 'Spark Remote Config',
      pill: s?.maintenanceMode ? 'Maintenance' : 'Normal',
      tone: s?.maintenanceMode
        ? 'bg-amber-500/15 text-amber-300'
        : 'bg-emerald-500/15 text-emerald-300',
    },
    {
      label: 'Campus Data',
      value: s ? `${s.contactsCount} Contacts` : '—',
      sub: s?.messWeekOf
        ? `Mess Week of ${s.messWeekOf} · ${s.broadcastsSent} pushes sent`
        : 'Synced via Remote Config',
      pill: 'Spark Free',
      tone: 'bg-emerald-500/15 text-emerald-300',
    },
  ];

  const actions: Array<{ id: NavSection; label: string; desc: string; icon: typeof BellRing }> = [
    {
      id: 'broadcasts',
      label: 'Send Push Broadcast',
      desc: 'Notify all users or a hostel segment instantly.',
      icon: BellRing,
    },
    {
      id: 'banner',
      label: 'Update Home Banner',
      desc: 'Publish or clear the live Home announcement card.',
      icon: Megaphone,
    },
    {
      id: 'mess',
      label: 'Edit Mess Menu',
      desc: 'Manage Boys / Girls dishes and meal timings.',
      icon: UtensilsCrossed,
    },
    {
      id: 'contacts',
      label: 'Manage Contacts',
      desc: 'Add, edit, or verify campus emergency desks.',
      icon: Contact,
    },
    {
      id: 'calendar',
      label: 'Academic Calendar',
      desc: 'Manage holidays, exams, and working-Saturday swaps.',
      icon: CalendarDays,
    },
    {
      id: 'updates',
      label: 'App Update & Flags',
      desc: 'Control latest/min semver and maintenance mode.',
      icon: ShieldCheck,
    },
    {
      id: 'versions',
      label: 'Version History',
      desc: 'Inspect recent publishes and roll back safely.',
      icon: History,
    },
  ];

  return (
    <div className="space-y-6">
      <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        {cards.map((c) => (
          <div
            key={c.label}
            className="rounded-2xl border border-white/8 bg-[#141418] p-4"
          >
            <div className="flex items-center justify-between gap-2">
              <span className="text-xs font-medium text-zinc-400">{c.label}</span>
              <span className={`rounded-full px-2 py-0.5 text-[11px] font-medium ${c.tone}`}>
                {c.pill}
              </span>
            </div>
            <div className="mt-2.5 truncate text-xl font-semibold tracking-tight text-white">
              {c.value}
            </div>
            <p className="mt-1 truncate text-xs text-zinc-500">{c.sub}</p>
          </div>
        ))}
      </div>

      <div>
        <h3 className="mb-3 text-xs font-semibold uppercase tracking-wider text-zinc-500">
          Quick Actions
        </h3>
        <div className="grid gap-3 md:grid-cols-2 xl:grid-cols-3">
          {actions.map((a) => {
            const Icon = a.icon;
            return (
              <button
                key={a.id}
                onClick={() => onNavigate(a.id)}
                className="group flex items-start justify-between gap-3 rounded-2xl border border-white/8 bg-[#141418] p-4 text-left transition hover:border-[#0A84FF]/40 hover:bg-[#191920]"
              >
                <div className="flex items-start gap-3">
                  <div className="flex h-9 w-9 shrink-0 items-center justify-center rounded-xl bg-[#0A84FF]/12 text-[#0A84FF]">
                    <Icon className="h-4.5 w-4.5" />
                  </div>
                  <div>
                    <div className="text-sm font-semibold text-white">{a.label}</div>
                    <p className="mt-0.5 text-xs text-zinc-400">{a.desc}</p>
                  </div>
                </div>
                <ArrowUpRight className="h-4 w-4 shrink-0 text-zinc-600 transition group-hover:text-[#0A84FF]" />
              </button>
            );
          })}
        </div>
      </div>
    </div>
  );
}
