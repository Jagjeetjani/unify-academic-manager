import type {
  BroadcastEntry,
  RemoteConfigResponse,
  RemoteConfigValues,
  RemoteConfigVersion,
  StatusResponse,
} from './types';

async function requestJson<T>(url: string, init?: RequestInit): Promise<T> {
  const res = await fetch(url, {
    headers: { 'Content-Type': 'application/json', ...(init?.headers || {}) },
    ...init,
  });
  const data = await res.json().catch(() => ({}));
  if (!res.ok || data?.ok === false) {
    throw new Error(data?.error || `Request failed (${res.status})`);
  }
  return data as T;
}

export const adminApi = {
  getStatus: () => requestJson<StatusResponse>('/api/status'),
  reconnect: () => requestJson<StatusResponse>('/api/reconnect', { method: 'POST' }),
  getRemoteConfig: () => requestJson<RemoteConfigResponse>('/api/remote-config'),
  publishConfigKey: <K extends keyof RemoteConfigValues>(key: K, value: RemoteConfigValues[K]) =>
    requestJson<{ ok: boolean; versionNumber: string | null; updateTime: string | null }>(
      `/api/remote-config/${key}`,
      { method: 'PUT', body: JSON.stringify({ value }) },
    ),
  getVersions: () =>
    requestJson<{ ok: boolean; versions: RemoteConfigVersion[] }>('/api/remote-config/versions'),
  rollback: (versionNumber: number) =>
    requestJson<{ ok: boolean; versionNumber: string | null }>('/api/remote-config/rollback', {
      method: 'POST',
      body: JSON.stringify({ versionNumber }),
    }),
  getBroadcastHistory: () =>
    requestJson<{ ok: boolean; history: BroadcastEntry[] }>('/api/broadcast/history'),
  sendBroadcast: (payload: { topic: string; title: string; body: string; route: string }) =>
    requestJson<{ ok: boolean; messageId: string; history: BroadcastEntry[] }>('/api/broadcast', {
      method: 'POST',
      body: JSON.stringify(payload),
    }),
};
