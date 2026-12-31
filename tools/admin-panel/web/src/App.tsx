import { useCallback, useEffect, useState } from 'react';
import {
  LayoutDashboard,
  BellRing,
  Megaphone,
  UtensilsCrossed,
  Contact,
  CalendarDays,
  ShieldCheck,
  History,
  RefreshCw,
} from 'lucide-react';
import { adminApi } from './api';
import type {
  BroadcastEntry,
  NavSection,
  RemoteConfigValues,
  RemoteConfigVersion,
  StatusResponse,
} from './types';
import { SetupBanner } from './components/SetupBanner';
import { OverviewView } from './components/OverviewView';
import { BroadcastsView } from './components/BroadcastsView';
import { BannerEditorView } from './components/BannerEditorView';
import { MessMenuEditorView } from './components/MessMenuEditorView';
import { ContactsEditorView } from './components/ContactsEditorView';
import { CalendarEditorView } from './components/CalendarEditorView';
import { UpdateFlagsView } from './components/UpdateFlagsView';
import { VersionsView } from './components/VersionsView';

const NAV_ITEMS: Array<{ id: NavSection; label: string; icon: typeof LayoutDashboard }> = [
  { id: 'overview', label: 'Dashboard', icon: LayoutDashboard },
  { id: 'broadcasts', label: 'Push Broadcasts', icon: BellRing },
  { id: 'banner', label: 'Home Banner', icon: Megaphone },
  { id: 'mess', label: 'Mess Menu', icon: UtensilsCrossed },
  { id: 'contacts', label: 'Campus Contacts', icon: Contact },
  { id: 'calendar', label: 'Academic Calendar', icon: CalendarDays },
  { id: 'updates', label: 'Updates & Flags', icon: ShieldCheck },
  { id: 'versions', label: 'Version History', icon: History },
];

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
  },
};

export default function App() {
  const [section, setSection] = useState<NavSection>('overview');
  const [status, setStatus] = useState<StatusResponse | null>(null);
  const [config, setConfig] = useState<RemoteConfigValues>(EMPTY_CONFIG);
  const [versions, setVersions] = useState<RemoteConfigVersion[]>([]);
  const [history, setHistory] = useState<BroadcastEntry[]>([]);
  const [loading, setLoading] = useState(false);
  const [toast, setToast] = useState<{ msg: string; type: 'success' | 'error' } | null>(null);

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
        const [rc, ver] = await Promise.all([
          adminApi.getRemoteConfig(),
          adminApi.getVersions(),
        ]);
        setConfig({
          mess_menu_json: rc.values.mess_menu_json || EMPTY_CONFIG.mess_menu_json,
          campus_contacts_json:
            rc.values.campus_contacts_json || EMPTY_CONFIG.campus_contacts_json,
          academic_calendar_json:
            rc.values.academic_calendar_json?.events
              ? rc.values.academic_calendar_json
              : EMPTY_CONFIG.academic_calendar_json,
          home_banner_json: rc.values.home_banner_json || EMPTY_CONFIG.home_banner_json,
          app_update_json: rc.values.app_update_json || EMPTY_CONFIG.app_update_json,
          feature_flags_json: rc.values.feature_flags_json || EMPTY_CONFIG.feature_flags_json,
        });
        setVersions(ver.versions);
      } else {
        setVersions([]);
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

  const activeTitle = NAV_ITEMS.find((i) => i.id === section)?.label || 'Dashboard';
  const connected = Boolean(status?.connected);

  return (
    <div className="flex min-h-screen bg-[#0A0A0C] text-[#F5F5F7]">
      <aside className="hidden w-60 shrink-0 flex-col border-r border-white/8 bg-[#0E0E12] p-4 lg:flex">
        <div className="mb-6 flex items-center gap-2.5 px-2">
          <div className="flex h-8 w-8 items-center justify-center rounded-xl bg-[#0A84FF] text-sm font-bold text-white">
            U
          </div>
          <div>
            <div className="text-sm font-semibold tracking-tight text-white">Unify Admin</div>
            <div className="text-[11px] text-zinc-500">Spark Control Center</div>
          </div>
        </div>

        <nav className="flex-1 space-y-1">
          {NAV_ITEMS.map((item) => {
            const Icon = item.icon;
            const active = section === item.id;
            return (
              <button
                key={item.id}
                onClick={() => setSection(item.id)}
                className={`flex w-full items-center gap-2.5 rounded-xl px-3 py-2 text-left text-xs font-medium transition ${
                  active
                    ? 'bg-[#0A84FF]/15 text-[#0A84FF]'
                    : 'text-zinc-400 hover:bg-white/5 hover:text-zinc-100'
                }`}
              >
                <Icon className="h-4 w-4" />
                {item.label}
              </button>
            );
          })}
        </nav>

        <div className="mt-4 rounded-xl border border-white/8 bg-[#141418] p-3 text-[11px]">
          <div className="flex items-center gap-1.5">
            <span
              className={`h-2 w-2 rounded-full ${
                connected ? 'bg-emerald-400' : 'bg-amber-400'
              }`}
            />
            <span className="font-medium text-zinc-200">
              {status?.projectId || 'unify-cu-app'}
            </span>
          </div>
          <div className="mt-1 text-zinc-500">
            {connected ? `Connected · 127.0.0.1:4174` : 'Local key setup needed'}
          </div>
        </div>
      </aside>

      <main className="flex-1 overflow-x-hidden">
        <header className="flex flex-wrap items-center justify-between gap-3 border-b border-white/8 bg-[#0A0A0C]/90 px-6 py-4 backdrop-blur">
          <div>
            <h1 className="text-lg font-semibold tracking-tight text-white">{activeTitle}</h1>
            <p className="text-xs text-zinc-500">
              Local-only Firebase Remote Config &amp; FCM Topic Console
            </p>
          </div>
          <div className="flex items-center gap-2.5">
            <span
              className={`inline-flex items-center gap-1.5 rounded-full px-3 py-1 text-xs font-medium ${
                connected
                  ? 'bg-emerald-500/15 text-emerald-300'
                  : 'bg-amber-500/15 text-amber-300'
              }`}
            >
              <span
                className={`h-1.5 w-1.5 rounded-full ${
                  connected ? 'bg-emerald-400' : 'bg-amber-400'
                }`}
              />
              {status?.projectId || 'unify-cu-app'} · {connected ? 'Connected' : 'Setup Needed'}
            </span>
            <button
              onClick={() => void loadAll(false)}
              disabled={loading}
              className="inline-flex items-center gap-1.5 rounded-xl border border-white/10 bg-[#141418] px-3 py-1.5 text-xs font-medium text-zinc-200 hover:bg-white/10 disabled:opacity-50"
            >
              <RefreshCw className={`h-3.5 w-3.5 ${loading ? 'animate-spin' : ''}`} />
              Refresh
            </button>
          </div>
        </header>

        <div className="mx-auto max-w-6xl p-6">
          <div className="mb-4 flex gap-1.5 overflow-x-auto pb-1 lg:hidden">
            {NAV_ITEMS.map((item) => (
              <button
                key={item.id}
                onClick={() => setSection(item.id)}
                className={`shrink-0 rounded-full px-3 py-1.5 text-xs font-medium ${
                  section === item.id ? 'bg-[#0A84FF] text-white' : 'bg-[#141418] text-zinc-400'
                }`}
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
            <OverviewView status={status} onNavigate={setSection} />
          )}
          {section === 'broadcasts' && (
            <BroadcastsView
              connected={connected}
              history={history}
              onHistoryUpdated={setHistory}
              onToast={showToast}
            />
          )}
          {section === 'banner' && (
            <BannerEditorView
              connected={connected}
              initial={config.home_banner_json}
              onPublished={(next) => {
                setConfig((c) => ({ ...c, home_banner_json: next }));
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
          {section === 'updates' && (
            <UpdateFlagsView
              connected={connected}
              initialUpdate={config.app_update_json}
              initialFlags={config.feature_flags_json}
              onUpdatePublished={(next) => {
                setConfig((c) => ({ ...c, app_update_json: next }));
                void loadAll(false);
              }}
              onFlagsPublished={(next) => {
                setConfig((c) => ({ ...c, feature_flags_json: next }));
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
        </div>
      </main>

      {toast && (
        <div
          className={`fixed bottom-5 right-5 z-50 rounded-xl border px-4 py-2.5 text-xs font-medium shadow-2xl ${
            toast.type === 'error'
              ? 'border-red-500/40 bg-[#1a1012] text-red-200'
              : 'border-emerald-500/40 bg-[#0e1a14] text-emerald-200'
          }`}
        >
          {toast.msg}
        </div>
      )}
    </div>
  );
}
