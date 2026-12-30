import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import admin from 'firebase-admin';
import { getRemoteConfig } from 'firebase-admin/remote-config';
import { getMessaging } from 'firebase-admin/messaging';

const __dirname = path.dirname(fileURLToPath(import.meta.url));

export const PROJECT_ID = process.env.FIREBASE_PROJECT_ID || 'unify-cu-app';
export const SERVICE_ACCOUNT_PATH = path.join(__dirname, 'service-account.json');
export const HISTORY_PATH = path.join(__dirname, 'broadcast-history.json');

export const REMOTE_CONFIG_KEYS = [
  'mess_menu_json',
  'campus_contacts_json',
  'home_banner_json',
  'app_update_json',
  'feature_flags_json',
];

export const ALLOWED_TOPICS = new Set([
  'all_users',
  'hostel_boys',
  'hostel_girls',
  'day_scholars',
]);

export const ALLOWED_ROUTES = new Set([
  '/home',
  '/notices',
  '/academics',
  '/academics?tab=marks',
  '/academics?tab=results',
  '/datesheet',
  '/contacts',
  '/attendance',
  '/timetable',
  '/fees',
  '/settings',
]);

export const ALLOWED_BANNER_TONES = new Set([
  'info',
  'warning',
  'urgent',
  'success',
]);

let appInstance = null;
let authSource = null;
let initError = null;

function resolveCredential() {
  if (fs.existsSync(SERVICE_ACCOUNT_PATH)) {
    const raw = JSON.parse(fs.readFileSync(SERVICE_ACCOUNT_PATH, 'utf8'));
    if (!raw || !raw.project_id || !raw.private_key || !raw.client_email) {
      throw new Error('service-account.json is missing required Firebase Admin fields.');
    }
    return {
      credential: admin.credential.cert(raw),
      source: 'service-account.json',
      projectId: raw.project_id,
    };
  }
  const envCred = process.env.GOOGLE_APPLICATION_CREDENTIALS?.trim();
  if (envCred && fs.existsSync(envCred)) {
    return {
      credential: admin.credential.applicationDefault(),
      source: 'GOOGLE_APPLICATION_CREDENTIALS',
      projectId: PROJECT_ID,
    };
  }
  return null;
}

export function initFirebaseAdmin({ force = false } = {}) {
  if (appInstance && !force) {
    return getConnectionState();
  }
  initError = null;
  try {
    const resolved = resolveCredential();
    if (!resolved) {
      authSource = null;
      return getConnectionState();
    }
    if (admin.apps.length > 0 && force) {
      appInstance = admin.apps[0];
    } else if (!appInstance) {
      appInstance = admin.initializeApp({
        credential: resolved.credential,
        projectId: resolved.projectId,
      });
    }
    authSource = resolved.source;
  } catch (err) {
    appInstance = null;
    authSource = null;
    initError = err instanceof Error ? err.message : String(err);
  }
  return getConnectionState();
}

export function getConnectionState() {
  return {
    connected: Boolean(appInstance),
    projectId: appInstance?.options?.projectId || PROJECT_ID,
    authSource,
    serviceAccountExists: fs.existsSync(SERVICE_ACCOUNT_PATH),
    serviceAccountPath: 'tools/admin-panel/server/service-account.json',
    error: initError,
  };
}

export function requireRemoteConfig() {
  if (!appInstance) initFirebaseAdmin();
  if (!appInstance) {
    const err = new Error('Firebase Admin credentials not found.');
    err.statusCode = 503;
    throw err;
  }
  return getRemoteConfig(appInstance);
}

export function requireMessaging() {
  if (!appInstance) initFirebaseAdmin();
  if (!appInstance) {
    const err = new Error('Firebase Admin credentials not found.');
    err.statusCode = 503;
    throw err;
  }
  return getMessaging(appInstance);
}

export function safeParseJson(raw, fallback) {
  if (typeof raw !== 'string' || !raw.trim()) return fallback;
  try {
    return JSON.parse(raw);
  } catch {
    return fallback;
  }
}

export function validateRemoteConfigValue(key, value) {
  if (!REMOTE_CONFIG_KEYS.includes(key)) {
    return `Unsupported Remote Config key: ${key}`;
  }
  if (!value || typeof value !== 'object' || Array.isArray(value)) {
    return `${key} must be a JSON object.`;
  }

  switch (key) {
    case 'home_banner_json': {
      const tone = String(value.tone ?? 'info').toLowerCase();
      if (!ALLOWED_BANNER_TONES.has(tone)) {
        return `Invalid banner tone "${tone}". Allowed: info, warning, urgent, success.`;
      }
      const route = String(value.route ?? '').trim();
      if (route && !ALLOWED_ROUTES.has(route)) {
        return `Invalid banner route "${route}". Use an allowlisted Unify route.`;
      }
      return null;
    }
    case 'app_update_json': {
      const semver = /^v?\d+\.\d+\.\d+(?:[-+][\w.-]+)?$/i;
      if (!semver.test(String(value.latestVersion ?? '').trim())) {
        return 'latestVersion must be valid semver (e.g., 1.1.0).';
      }
      if (!semver.test(String(value.minSupportedVersion ?? '').trim())) {
        return 'minSupportedVersion must be valid semver (e.g., 1.0.0).';
      }
      const url = String(value.updateUrl ?? '').trim();
      if (url && !url.startsWith('https://')) {
        return 'updateUrl must start with https:// (or be empty).';
      }
      return null;
    }
    case 'feature_flags_json': {
      if (typeof value.maintenanceMode !== 'boolean' || typeof value.adsEnabled !== 'boolean') {
        return 'maintenanceMode and adsEnabled must be booleans.';
      }
      return null;
    }
    case 'mess_menu_json': {
      if (!value.days || typeof value.days !== 'object') {
        return 'mess_menu_json must include a "days" object.';
      }
      return null;
    }
    case 'campus_contacts_json': {
      if (typeof value.schemaVersion !== 'number' || !Array.isArray(value.contacts)) {
        return 'campus_contacts_json must include numeric schemaVersion and contacts array.';
      }
      for (const c of value.contacts) {
        if (!c || typeof c.id !== 'string' || !c.id.trim() || typeof c.title !== 'string' || !c.title.trim()) {
          return 'Every contact must have non-empty string id and title.';
        }
      }
      return null;
    }
    default:
      return null;
  }
}

export function readBroadcastHistory() {
  if (!fs.existsSync(HISTORY_PATH)) return [];
  try {
    const parsed = JSON.parse(fs.readFileSync(HISTORY_PATH, 'utf8'));
    return Array.isArray(parsed) ? parsed : [];
  } catch {
    return [];
  }
}

export function appendBroadcastHistory(entry) {
  const current = readBroadcastHistory();
  const next = [entry, ...current].slice(0, 100);
  fs.writeFileSync(HISTORY_PATH, JSON.stringify(next, null, 2), 'utf8');
  return next;
}
