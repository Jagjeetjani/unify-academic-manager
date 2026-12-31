import { useCallback, useEffect, useState } from 'react';
import {
  LayoutDashboard,
  Bug,
  Inbox,
  Megaphone,
  UtensilsCrossed,
  Contact,
  CalendarDays,
  History,
  BellRing,
  Package,
  RefreshCw,
  Sun,
  Moon,
} from 'lucide-react';
import { adminApi } from './api';
import type {
  BroadcastEntry,
  NavSection,
  RemoteConfigValues,
  RemoteConfigVersion,
  StatsResponse,
  StatusResponse,
} from './types';
import { SetupBanner } from './components/SetupBanner';
import { OverviewView } from './components/OverviewView';
import { CrashesView } from './components/CrashesView';
import { FeedbackInboxView } from './components/FeedbackInboxView';
import { BannerFlagsView } from './components/BannerFlagsView';
import { MessMenuEditorView } from './components/MessMenuEditorView';
import { ContactsEditorView } from './components/ContactsEditorView';
import { CalendarEditorView } from './components/CalendarEditorView';
import { VersionsView } from './components/VersionsView';
import { BroadcastsView } from './components/BroadcastsView';
import { BuildsUpdatesView } from './components/BuildsUpdatesView';

const NAV_GROUPS: Array<{
  title: string;
  items: Array<{ id: NavSection; label: string; icon: typeof LayoutDashboard }>;
}> = [
  {
    title: 'Monitor',
    items: [
      { id: 'overview', label: 'Overview', icon: LayoutDashboard },
      { id: 'crashes', label: 'Crashes', icon: Bug },
      { id: 'feedback', label: 'Feedback Inbox', icon: Inbox },
    ],
  },
  {
    title: 'Content & Config',
    items: [
      { id: 'banner_flags', label: 'Banner & Flags', icon: Megaphone },
      { id: 'mess', label: 'Mess Menu', icon: UtensilsCrossed },
      { id: 'contacts', label: 'Campus Contacts', icon: Contact },
      { id: 'calendar', label: 'Academic Calendar', icon: CalendarDays },
      { id: 'versions', label: 'Time-Machine', icon: History },
    ],
  },
  {
    title: 'Distribution',
    items: [
      { id: 'broadcasts', label: 'Broadcasts', icon: BellRing },
      { id: 'builds', label: 'Builds & Updates', icon: Package },
    ],
  },
];

const ALL_NAV = NAV_GROUPS.flatMap((g) => g.items);

const EMPTY_CONFIG: RemoteConfigValues = {
  mess_menu_json: { version: 1, weekOf: '', timings: {}, days: {} },
  campus_contacts_json: {
    schemaVersion: 1,
    lastVerified: '',
    helplineIvr: [],
    infoDesks: [],
    contacts: [],
  },
  academic_calendar_json: {
    semester: '',
    session: '',
    updatedAt: '',
    events: [],
  },
  home_banner_json: {
    id: '',
    title: '',
    body: '',
    route: '',
    tone: 'info',
    dismissible: true,
  },
  app_update_json: {
    latestVersion: '1.0.0',
    minSupportedVersion: '1.0.0',
    updateUrl: '',
    notes: '',
  },
  feature_flags_json: {
    maintenanceMode: false,
    adsEnabled: false,
    duoEnabled: true,
    wrappedEnabled: true,
  },
};

export default function App() {
  const [section, setSection] = useState<NavSection>('overview');
  const [theme, setTheme] = useState<'light' | 'dark'>(() => {
    const saved = localStorage.getItem('unify-admin-theme');
    return saved === 'light' ? 'light' : 'dark';
  });
  const [status, setStatus] = useState<StatusResponse | null>(null);
  const [stats, setStats] = useState<StatsResponse | null>(null);
  const [config, setConfig] = useState<RemoteConfigValues>(EMPTY_CONFIG);
  const [versions, setVersions] = useState<RemoteConfigVersion[]>([]);
  const [history, setHistory] = useState<BroadcastEntry[]>([]);
  const [loading, setLoading] = useState(false);
  const [toast, setToast] = useState<{ msg: string; type: 'success' | 'error' } | null>(null);

  useEffect(() => {
    const root = document.documentElement;
    if (theme === 'dark') {
      root.classList.add('dark');
    } else {
      root.classList.remove('dark');
    }
    localStorage.setItem('unify-admin-theme', theme);
  }, [theme]);

  const showToast = useCallback((msg: string, type: 'success' | 'error' = 'success') => {
    setToast({ msg, type });
    setTimeout(() => setToast((cur) => (cur?.msg === msg ? null : cur)), 3500);
  }, []);

  const loadAll = useCallback(async (reconnectFirst = false) => {
    setLoading(true);
    try {
      const st = reconnectFirst ? await adminApi.reconnect() : await adminApi.getStatus();
      const refreshedStatus = reconnectFirst ? await adminApi.getStatus() : st;
      setStatus(refreshedStatus);

      const hist = await adminApi.getBroadcastHistory().catch(() => ({ ok: true, history: [] }));
      setHistory(hist.history);

      if (refreshedStatus.connected) {
        const [rc, ver, statsRes] = await Promise.all([
          adminApi.getRemoteConfig(),
          adminApi.getVersions(),
          adminApi.getStats().catch(() => null),
        ]);
        setConfig({
          mess_menu_json: rc.values.mess_menu_json || EMPTY_CONFIG.mess_menu_json,
          campus_contacts_json:
            rc.values.campus_contacts_json || EMPTY_CONFIG.campus_contacts_json,
          academic_calendar_json: rc.values.academic_calendar_json?.events
            ? rc.values.academic_calendar_json
            : EMPTY_CONFIG.academic_calendar_json,
          home_banner_json: rc.values.home_banner_json || EMPTY_CONFIG.home_banner_json,
          app_update_json: rc.values.app_update_json || EMPTY_CONFIG.app_update_json,
          feature_flags_json: {
            ...EMPTY_CONFIG.feature_flags_json,
            ...(rc.values.feature_flags_json || {}),
          },
        });
        setVersions(ver.versions);
        if (statsRes) setStats(statsRes);
      } else {
        setVersions([]);
        setStats(null);
      }
    } catch (err) {
      showToast(err instanceof Error ? err.message : 'Unable to reach local server.', 'error');
    } finally {
      setLoading(false);
    }
  }, [showToast]);

  useEffect(() => {
    void loadAll(false);
  }, [loadAll]);

  const activeTitle = ALL_NAV.find((i) => i.id === section)?.label || 'Overview';
  const connected = Boolean(status?.connected);

  return (
    <div
      className="flex min-h-screen transition-colors duration-200"
      style={{ backgroundColor: 'var(--bg)', color: 'var(--text)' }}
    >
      <aside
        className="hidden w-60 shrink-0 flex-col border-r p-4 lg:flex"
        style={{
          backgroundColor: 'var(--sidebar-bg)',
          borderColor: 'var(--border)',
        }}
      >
        <div className="mb-5 flex items-center gap-2.5 px-2">
          <div
            className="flex h-8 w-8 items-center justify-center rounded-xl text-sm font-bold text-white"
            style={{ backgroundColor: 'var(--accent)' }}
          >
            U
          </div>
          <div>
            <div className="text-[13.5px] font-semibold tracking-tight">Unify</div>
            <div className="text-[11px]" style={{ color: 'var(--text-muted)' }}>
              Command Center
            </div>
          </div>
        </div>

        <nav className="flex-1 space-y-5 overflow-y-auto pr-0.5">
          {NAV_GROUPS.map((group) => (
            <div key={group.title}>
              <div
                className="mb-1.5 px-2.5 text-[10.5px] font-semibold uppercase tracking-wider"
                style={{ color: 'var(--text-subtle)' }}
              >
                {group.title}
              </div>
              <div className="space-y-0.5">
                {group.items.map((item) => {
                  const Icon = item.icon;
                  const active = section === item.id;
                  const badge =
                    item.id === 'feedback' && (stats?.openFeedbackCount ?? 0) > 0
                      ? stats!.openFeedbackCount
                      : 0;
                  return (
                    <button
                      key={item.id}
                      onClick={() => setSection(item.id)}
                      className="flex w-full items-center gap-2.5 rounded-xl px-2.5 py-2 text-left text-[12.5px] font-medium transition"
                      style={{
                        backgroundColor: active ? 'var(--accent-soft)' : 'transparent',
                        color: active ? 'var(--accent)' : 'var(--text-muted)',
                      }}
                    >
                      <Icon className="h-4 w-4 shrink-0" />
                      <span className="flex-1 truncate">{item.label}</span>
                      {badge > 0 && (
                        <span
                          className="rounded-full px-1.5 py-0.5 text-[10px] font-semibold text-white"
                          style={{ backgroundColor: 'var(--accent)' }}
                        >
                          {badge}
                        </span>
                      )}
                    </button>
                  );
                })}
              </div>
            </div>
          ))}
        </nav>

        <div className="mt-4 space-y-2.5 border-t pt-3.5" style={{ borderColor: 'var(--border)' }}>
          <button
            onClick={() => setTheme((t) => (t === 'dark' ? 'light' : 'dark'))}
            className="flex w-full items-center justify-between rounded-xl px-3 py-2 text-xs font-medium transition apple-btn-secondary"
          >
            <span className="inline-flex items-center gap-2">
              {theme === 'dark' ? <Sun className="h-3.5 w-3.5" /> : <Moon className="h-3.5 w-3.5" />}
              {theme === 'dark' ? 'Light Mode' : 'Dark Mode'}
            </span>
            <span className="text-[10.5px]" style={{ color: 'var(--text-subtle)' }}>
              {theme === 'dark' ? 'Dark' : 'Light'}
            </span>
          </button>

          <div
            className="rounded-xl border px-3 py-2 text-[11px]"
            style={{ backgroundColor: 'var(--surface)', borderColor: 'var(--border)' }}
          >
            <div className="flex items-center gap-1.5">
              <span
                className={`h-2 w-2 rounded-full ${
                  connected ? 'bg-emerald-500' : 'bg-amber-500'
                }`}
              />
              <span className="font-medium">{status?.projectId || 'unify-cu-app'}</span>
            </div>
            <div className="mt-0.5" style={{ color: 'var(--text-muted)' }}>
              {connected ? 'Spark Free · 127.0.0.1:4174' : 'Service key needed'}
            </div>
          </div>
        </div>
      </aside>

      <main className="flex-1 overflow-x-hidden">
        <header
          className="sticky top-0 z-20 flex flex-wrap items-center justify-between gap-3 border-b px-6 py-3.5 backdrop-blur-md"
          style={{
            backgroundColor: theme === 'dark' ? 'rgba(0,0,0,0.82)' : 'rgba(245,245,247,0.86)',
            borderColor: 'var(--border)',
          }}
        >
          <div>
            <h1 className="text-lg font-semibold tracking-tight">{activeTitle}</h1>
            <p className="text-[11.5px]" style={{ color: 'var(--text-muted)' }}>
              Unify Command Center · RC v{status?.versionNumber || '—'}
            </p>
          </div>
          <div className="flex items-center gap-2">
            <button
              onClick={() => setTheme((t) => (t === 'dark' ? 'light' : 'dark'))}
              className="inline-flex h-8 w-8 items-center justify-center rounded-lg apple-btn-secondary lg:hidden"
              title="Toggle theme"
            >
              {theme === 'dark' ? <Sun className="h-3.5 w-3.5" /> : <Moon className="h-3.5 w-3.5" />}
            </button>
            <button
              onClick={() => void loadAll(false)}
              disabled={loading}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium apple-btn-secondary disabled:opacity-50"
            >
              <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
              Refresh
            </button>
          </div>
        </header>

        <div className="mx-auto max-w-6xl p-6">
          <div className="mb-4 flex gap-1.5 overflow-x-auto pb-1 lg:hidden">
            {ALL_NAV.map((item) => (
              <button
                key={item.id}
                onClick={() => setSection(item.id)}
                className="shrink-0 rounded-full px-3 py-1.5 text-xs font-medium"
                style={{
                  backgroundColor: section === item.id ? 'var(--accent)' : 'var(--surface)',
                  color: section === item.id ? '#ffffff' : 'var(--text-muted)',
                  border: `1px solid ${section === item.id ? 'transparent' : 'var(--border)'}`,
                }}
              >
                {item.label}
              </button>
            ))}
          </div>

          {status && !status.connected && (
            <SetupBanner
              projectId={status.projectId}
              serviceAccountPath={status.serviceAccountPath}
              error={status.error}
              busy={loading}
              onRetry={() => void loadAll(true)}
            />
          )}

          {section === 'overview' && (
            <OverviewView
              connected={connected}
              status={status}
              stats={stats}
              flags={config.feature_flags_json}
              banner={config.home_banner_json}
              onRefreshAll={() => void loadAll(false)}
              onNavigate={setSection}
              onToast={showToast}
            />
          )}
          {section === 'crashes' && <CrashesView connected={connected} />}
          {section === 'feedback' && (
            <FeedbackInboxView
              connected={connected}
              onUpdated={() => void loadAll(false)}
              onToast={showToast}
            />
          )}
          {section === 'banner_flags' && (
            <BannerFlagsView
              connected={connected}
              initialBanner={config.home_banner_json}
              initialFlags={config.feature_flags_json}
              onBannerPublished={(next) => {
                setConfig((c) => ({ ...c, home_banner_json: next }));
                void loadAll(false);
              }}
              onFlagsPublished={(next) => {
                setConfig((c) => ({ ...c, feature_flags_json: next }));
                void loadAll(false);
              }}
              onToast={showToast}
            />
          )}
          {section === 'mess' && (
            <MessMenuEditorView
              connected={connected}
              initial={config.mess_menu_json}
              onPublished={(next) => {
                setConfig((c) => ({ ...c, mess_menu_json: next }));
                void loadAll(false);
              }}
              onToast={showToast}
            />
          )}
          {section === 'contacts' && (
            <ContactsEditorView
              connected={connected}
              initial={config.campus_contacts_json}
              onPublished={(next) => {
                setConfig((c) => ({ ...c, campus_contacts_json: next }));
                void loadAll(false);
              }}
              onToast={showToast}
            />
          )}
          {section === 'calendar' && (
            <CalendarEditorView
              connected={connected}
              initial={config.academic_calendar_json}
              onPublished={(next) => {
                setConfig((c) => ({ ...c, academic_calendar_json: next }));
                void loadAll(false);
              }}
              onToast={showToast}
            />
          )}
          {section === 'versions' && (
            <VersionsView
              connected={connected}
              versions={versions}
              currentVersion={status?.versionNumber || null}
              onRolledBack={() => void loadAll(false)}
              onToast={showToast}
            />
          )}
          {section === 'broadcasts' && (
            <BroadcastsView
              connected={connected}
              history={history}
              onHistoryUpdated={setHistory}
              onToast={showToast}
            />
          )}
          {section === 'builds' && (
            <BuildsUpdatesView
              connected={connected}
              initialUpdate={config.app_update_json}
              onUpdatePublished={(next) => {
                setConfig((c) => ({ ...c, app_update_json: next }));
                void loadAll(false);
              }}
              onToast={showToast}
            />
          )}
        </div>
      </main>

      {toast && (
        <div
          className={`fixed bottom-5 right-5 z-50 rounded-xl border px-4 py-2.5 text-xs font-medium shadow-lg ${
            toast.type === 'error'
              ? 'border-red-500/40 bg-red-950 text-red-100'
              : 'border-emerald-500/40 bg-emerald-950 text-emerald-100'
          }`}
        >
          {toast.msg}
        </div>
      )}
    </div>
  );
}
