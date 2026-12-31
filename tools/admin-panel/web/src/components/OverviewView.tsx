import { useCallback, useEffect, useState } from 'react';
import {
  Activity,
  Trash2,
  ShieldAlert,
  Users,
  Smartphone,
  HeartHandshake,
  MessageSquare,
  ArrowUpRight,
  RefreshCw,
} from 'lucide-react';
import { adminApi } from '../api';
import type {
  CuimsHealthResponse,
  FeatureFlagsConfig,
  HomeBannerConfig,
  NavSection,
  StatsResponse,
  StatusResponse,
} from '../types';

interface OverviewViewProps {
  connected: boolean;
  status: StatusResponse | null;
  stats: StatsResponse | null;
  flags: FeatureFlagsConfig;
  banner: HomeBannerConfig;
  onRefreshAll: () => void;
  onNavigate: (section: NavSection) => void;
  onToast: (msg: string, type?: 'success' | 'error') => void;
}

export function OverviewView({
  connected,
  status,
  stats,
  flags,
  banner,
  onRefreshAll,
  onNavigate,
  onToast,
}: OverviewViewProps) {
  const [health, setHealth] = useState<CuimsHealthResponse | null>(null);
  const [probing, setProbing] = useState(false);
  const [cleaning, setCleaning] = useState(false);
  const [togglingMaint, setTogglingMaint] = useState(false);

  const probeCuims = useCallback(async () => {
    setProbing(true);
    try {
      const res = await adminApi.getCuimsHealth();
      setHealth(res);
    } catch {
      setHealth({
        ok: false,
        statusCode: 0,
        latencyMs: 0,
        checkedAt: new Date().toISOString(),
        error: 'Probe failed',
      });
    } finally {
      setProbing(false);
    }
  }, []);

  useEffect(() => {
    void probeCuims();
  }, [probeCuims]);

  async function handleCleanupCodes() {
    setCleaning(true);
    try {
      const res = await adminApi.cleanupDuoCodes();
      onToast(`Cleaned up ${res.deletedCount} expired Duo code${res.deletedCount === 1 ? '' : 's'}.`);
      onRefreshAll();
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Cleanup failed.', 'error');
    } finally {
      setCleaning(false);
    }
  }

  async function handleToggleMaintenanceBanner() {
    setTogglingMaint(true);
    try {
      const turningOn = !flags.maintenanceMode;
      const nextFlags: FeatureFlagsConfig = {
        ...flags,
        maintenanceMode: turningOn,
      };
      await adminApi.publishConfigKey('feature_flags_json', nextFlags);
      if (turningOn) {
        const stamp = new Date().toISOString().replace(/[-:TZ.]/g, '').slice(0, 12);
        await adminApi.publishConfigKey('home_banner_json', {
          id: `cuims-maint-${stamp}`,
          title: 'CUIMS Maintenance',
          body: 'CUIMS is temporarily slow or unreachable. Cached data remains available.',
          route: '',
          tone: 'warning',
          dismissible: true,
        });
      } else if (banner.id.startsWith('cuims-maint-')) {
        await adminApi.publishConfigKey('home_banner_json', {
          id: '',
          title: '',
          body: '',
          route: '',
          tone: 'info',
          dismissible: true,
        });
      }
      onToast(turningOn ? 'Maintenance mode & banner enabled.' : 'Maintenance mode disabled.');
      onRefreshAll();
    } catch (err) {
      onToast(err instanceof Error ? err.message : 'Failed to toggle maintenance.', 'error');
    } finally {
      setTogglingMaint(false);
    }
  }

  const totalOs = (stats?.androidCount ?? 0) + (stats?.iosCount ?? 0);
  const androidPct = totalOs > 0 ? Math.round(((stats?.androidCount ?? 0) / totalOs) * 100) : 0;
  const iosPct = totalOs > 0 ? 100 - androidPct : 0;

  const kpis = [
    {
      label: 'Total Installs',
      value: stats ? String(stats.totalInstalls) : '—',
      sub: 'Anonymous heartbeats',
      icon: Smartphone,
    },
    {
      label: 'Used Today (DAU)',
      value: stats ? String(stats.dau) : '—',
      sub: 'Unique devices today',
      icon: Activity,
    },
    {
      label: '7-Day Active (WAU)',
      value: stats ? String(stats.wau) : '—',
      sub: 'Rolling 7-day window',
      icon: Users,
    },
    {
      label: 'Active Duos',
      value: stats ? String(stats.activeDuos) : '—',
      sub: stats ? `${stats.linkedUsers} linked users` : '1-to-1 Firestore pairs',
      icon: HeartHandshake,
    },
    {
      label: 'Open Feedback',
      value: stats ? String(stats.openFeedbackCount) : '—',
      sub: 'Tap to triage inbox',
      icon: MessageSquare,
      onClick: () => onNavigate('feedback'),
    },
  ];

  return (
    <div className="space-y-5">
      {/* KPI Grid */}
      <div className="grid gap-3.5 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-5">
        {kpis.map((k) => {
          const Icon = k.icon;
          return (
            <button
              key={k.label}
              type="button"
              onClick={k.onClick}
              disabled={!k.onClick}
              className={`apple-card p-4 text-left transition ${
                k.onClick ? 'cursor-pointer hover:opacity-90' : 'cursor-default'
              }`}
            >
              <div className="flex items-center justify-between">
                <span className="text-[11.5px] font-medium" style={{ color: 'var(--text-muted)' }}>
                  {k.label}
                </span>
                <Icon className="h-3.5 w-3.5" style={{ color: 'var(--accent)' }} />
              </div>
              <div className="mt-2 text-2xl font-semibold tracking-tight tabular-nums">
                {k.value}
              </div>
              <div className="mt-0.5 text-[11px]" style={{ color: 'var(--text-subtle)' }}>
                {k.sub}
              </div>
            </button>
          );
        })}
      </div>

      {/* Platform Split + Version Breakdown */}
      <div className="grid gap-4 lg:grid-cols-2">
        <div className="apple-card p-5">
          <div className="flex items-center justify-between">
            <h3 className="text-sm font-semibold">Platform Split</h3>
            <span className="text-xs tabular-nums" style={{ color: 'var(--text-muted)' }}>
              {totalOs} devices
            </span>
          </div>
          <div
            className="mt-4 flex h-2.5 w-full overflow-hidden rounded-full"
            style={{ backgroundColor: 'var(--surface-subtle)' }}
          >
            {totalOs > 0 && (
              <>
                <div
                  className="h-full bg-emerald-500 transition-all"
                  style={{ width: `${androidPct}%` }}
                />
                <div
                  className="h-full transition-all"
                  style={{ width: `${iosPct}%`, backgroundColor: 'var(--accent)' }}
                />
              </>
            )}
          </div>
          <div className="mt-3 flex items-center justify-between text-xs tabular-nums">
            <span className="inline-flex items-center gap-1.5">
              <span className="h-2 w-2 rounded-full bg-emerald-500" />
              Android: <strong>{stats?.androidCount ?? 0}</strong> ({androidPct}%)
            </span>
            <span className="inline-flex items-center gap-1.5">
              <span className="h-2 w-2 rounded-full" style={{ backgroundColor: 'var(--accent)' }} />
              iOS: <strong>{stats?.iosCount ?? 0}</strong> ({iosPct}%)
            </span>
          </div>
        </div>

        <div className="apple-card p-5">
          <div className="flex items-center justify-between">
            <h3 className="text-sm font-semibold">App Versions</h3>
            <span className="text-[11px]" style={{ color: 'var(--text-subtle)' }}>
              Sample: {stats?.versionSampleSize ?? 0} recent pings
            </span>
          </div>
          {!stats || stats.versionBreakdown.length === 0 ? (
            <p className="mt-4 text-xs" style={{ color: 'var(--text-muted)' }}>
              No version heartbeats recorded yet.
            </p>
          ) : (
            <div className="mt-3 space-y-2">
              {stats.versionBreakdown.map((v) => {
                const pct =
                  stats.versionSampleSize > 0
                    ? Math.round((v.count / stats.versionSampleSize) * 100)
                    : 0;
                return (
                  <div key={v.version} className="space-y-1">
                    <div className="flex justify-between text-xs tabular-nums">
                      <span className="font-medium">v{v.version}</span>
                      <span style={{ color: 'var(--text-muted)' }}>
                        {v.count} ({pct}%)
                      </span>
                    </div>
                    <div
                      className="h-1.5 w-full overflow-hidden rounded-full"
                      style={{ backgroundColor: 'var(--surface-subtle)' }}
                    >
                      <div
                        className="h-full rounded-full"
                        style={{ width: `${pct}%`, backgroundColor: 'var(--accent)' }}
                      />
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      </div>

      {/* Operations Row: CUIMS Uptime Probe + Duo Cleanup */}
      <div className="grid gap-4 lg:grid-cols-2">
        <div className="apple-card p-5 space-y-4">
          <div className="flex items-center justify-between gap-3">
            <div>
              <h3 className="text-sm font-semibold">CUIMS Uptime Probe</h3>
              <p className="text-xs" style={{ color: 'var(--text-muted)' }}>
                5s live check against students.cuchd.in
              </p>
            </div>
            <span
              className={`rounded-full px-2.5 py-0.5 text-[11px] font-medium ${
                health?.ok
                  ? 'bg-emerald-500/15 text-emerald-600 dark:text-emerald-400'
                  : 'bg-red-500/15 text-red-600 dark:text-red-400'
              }`}
            >
              {probing ? 'Checking...' : health?.ok ? 'Online' : 'Issue'}
            </span>
          </div>

          <div className="flex flex-wrap items-center gap-4 text-xs tabular-nums">
            <span>
              Status: <strong>{health?.statusCode || '—'}</strong>
            </span>
            <span>
              Latency: <strong>{health ? `${health.latencyMs} ms` : '—'}</strong>
            </span>
            <span style={{ color: 'var(--text-subtle)' }}>
              {health ? new Date(health.checkedAt).toLocaleTimeString() : ''}
            </span>
          </div>

          <div className="flex flex-wrap gap-2">
            <button
              onClick={() => void probeCuims()}
              disabled={probing}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium apple-btn-secondary disabled:opacity-50"
            >
              <RefreshCw className={`h-3.5 w-3.5 ${probing ? 'animate-spin' : ''}`} />
              Re-probe
            </button>
            <button
              onClick={() => void handleToggleMaintenanceBanner()}
              disabled={!connected || togglingMaint}
              className={`inline-flex items-center gap-1.5 rounded-[10px] px-3 py-1.5 text-xs font-semibold transition disabled:opacity-40 ${
                flags.maintenanceMode
                  ? 'bg-amber-500 text-black'
                  : 'apple-btn-secondary'
              }`}
            >
              <ShieldAlert className="h-3.5 w-3.5" />
              {flags.maintenanceMode ? 'Disable Maintenance Banner' : 'Enable Maintenance Banner'}
            </button>
          </div>
        </div>

        <div className="apple-card p-5 space-y-4">
          <div className="flex items-center justify-between gap-3">
            <div>
              <h3 className="text-sm font-semibold">Duo Pairing Hygiene</h3>
              <p className="text-xs" style={{ color: 'var(--text-muted)' }}>
                Remove expired 6-digit codes from Firestore
              </p>
            </div>
            <span
              className="rounded-full px-2.5 py-0.5 text-[11px] font-medium"
              style={{ backgroundColor: 'var(--pill-bg)', color: 'var(--text-muted)' }}
            >
              RC v{status?.versionNumber || '—'}
            </span>
          </div>

          <div className="flex flex-wrap items-center gap-4 text-xs tabular-nums">
            <span>
              Active codes: <strong>{stats?.activePairCodes ?? 0}</strong>
            </span>
            <span>
              Expired codes: <strong>{stats?.expiredPairCodes ?? 0}</strong>
            </span>
            <span>
              Pairs: <strong>{stats?.activeDuos ?? 0}</strong>
            </span>
          </div>

          <div className="flex flex-wrap gap-2">
            <button
              onClick={() => void handleCleanupCodes()}
              disabled={!connected || cleaning}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 text-xs font-medium apple-btn-primary disabled:opacity-40"
            >
              <Trash2 className="h-3.5 w-3.5" />
              {cleaning ? 'Cleaning...' : 'Clean Expired Duo Codes'}
            </button>
            <button
              onClick={() => onNavigate('broadcasts')}
              className="inline-flex items-center gap-1 px-3 py-1.5 text-xs font-medium apple-btn-secondary"
            >
              Send Broadcast <ArrowUpRight className="h-3.5 w-3.5" />
            </button>
          </div>
        </div>
      </div>
    </div>
  );
}
