import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import express from 'express';
import {
  ALLOWED_ROUTES,
  ALLOWED_TOPICS,
  REMOTE_CONFIG_KEYS,
  appendBroadcastHistory,
  getConnectionState,
  initFirebaseAdmin,
  readBroadcastHistory,
  requireMessaging,
  requireRemoteConfig,
  safeParseJson,
  validateRemoteConfigValue,
} from './firebaseClient.js';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const HOST = '127.0.0.1';
const PORT = Number(process.env.PORT || 4174);
const WEB_DIST_DIR = path.resolve(__dirname, '../web/dist');

const app = express();
app.disable('x-powered-by');
app.use(express.json({ limit: '1mb' }));

// Initialize Admin SDK once at startup without crashing if key is absent.
initFirebaseAdmin();

function sendError(res, err, fallbackStatus = 500) {
  const status = err?.statusCode || fallbackStatus;
  res.status(status).json({
    ok: false,
    error: err instanceof Error ? err.message : String(err),
  });
}

app.get('/api/status', async (_req, res) => {
  const conn = initFirebaseAdmin({ force: false });
  if (!conn.connected) {
    return res.json({
      ok: true,
      ...conn,
      needsSetup: true,
      versionNumber: null,
      updateTime: null,
      summary: null,
    });
  }

  try {
    const rc = requireRemoteConfig();
    const template = await rc.getTemplate();
    const params = template.parameters || {};
    const banner = safeParseJson(params.home_banner_json?.defaultValue?.value, {});
    const update = safeParseJson(params.app_update_json?.defaultValue?.value, {});
    const flags = safeParseJson(params.feature_flags_json?.defaultValue?.value, {});
    const contacts = safeParseJson(params.campus_contacts_json?.defaultValue?.value, {});
    const mess = safeParseJson(params.mess_menu_json?.defaultValue?.value, {});
    const calendar = safeParseJson(params.academic_calendar_json?.defaultValue?.value, {});
    const history = readBroadcastHistory();

    return res.json({
      ok: true,
      ...conn,
      needsSetup: false,
      versionNumber: template.version?.versionNumber || null,
      updateTime: template.version?.updateTime || null,
      summary: {
        bannerActive: Boolean(banner.id && (banner.title || banner.body)),
        bannerTitle: banner.title || '',
        latestVersion: update.latestVersion || '1.0.0',
        minSupportedVersion: update.minSupportedVersion || '1.0.0',
        maintenanceMode: Boolean(flags.maintenanceMode),
        contactsCount: Array.isArray(contacts.contacts) ? contacts.contacts.length : 0,
        calendarEventsCount: Array.isArray(calendar.events) ? calendar.events.length : 0,
        calendarSemester: calendar.semester || '',
        messWeekOf: mess.weekOf || '',
        broadcastsSent: history.length,
      },
    });
  } catch (err) {
    return res.status(500).json({
      ok: false,
      ...getConnectionState(),
      needsSetup: false,
      error: err instanceof Error ? err.message : String(err),
    });
  }
});

app.post('/api/reconnect', (_req, res) => {
  const conn = initFirebaseAdmin({ force: true });
  return res.json({
    ok: true,
    ...conn,
    needsSetup: !conn.connected,
  });
});

app.get('/api/remote-config', async (_req, res) => {
  try {
    const rc = requireRemoteConfig();
    const template = await rc.getTemplate();
    const params = template.parameters || {};
    const values = {};
    for (const key of REMOTE_CONFIG_KEYS) {
      values[key] = safeParseJson(params[key]?.defaultValue?.value, {});
    }
    return res.json({
      ok: true,
      etag: template.etag,
      versionNumber: template.version?.versionNumber || null,
      updateTime: template.version?.updateTime || null,
      values,
    });
  } catch (err) {
    return sendError(res, err);
  }
});

app.put('/api/remote-config/:key', async (req, res) => {
  const key = req.params.key;
  const payload = req.body?.value;

  const validationError = validateRemoteConfigValue(key, payload);
  if (validationError) {
    return res.status(400).json({ ok: false, error: validationError });
  }

  try {
    const rc = requireRemoteConfig();
    const template = await rc.getTemplate();
    template.parameters = template.parameters || {};
    const existingDesc = template.parameters[key]?.description || '';
    template.parameters[key] = {
      ...(template.parameters[key] || {}),
      defaultValue: { value: JSON.stringify(payload) },
      valueType: 'JSON',
      description: existingDesc,
    };
    const validated = await rc.validateTemplate(template);
    const published = await rc.publishTemplate(validated);
    return res.json({
      ok: true,
      key,
      etag: published.etag,
      versionNumber: published.version?.versionNumber || null,
      updateTime: published.version?.updateTime || null,
      value: payload,
    });
  } catch (err) {
    return sendError(res, err);
  }
});

app.get('/api/remote-config/versions', async (_req, res) => {
  try {
    const rc = requireRemoteConfig();
    const list = await rc.listVersions({ pageSize: 15 });
    const versions = (list.versions || []).map((v) => ({
      versionNumber: v.versionNumber,
      updateTime: v.updateTime,
      updateOrigin: v.updateOrigin,
      updateType: v.updateType,
      description: v.description || '',
    }));
    return res.json({ ok: true, versions });
  } catch (err) {
    return sendError(res, err);
  }
});

app.post('/api/remote-config/rollback', async (req, res) => {
  const versionNumber = Number(req.body?.versionNumber);
  if (!Number.isInteger(versionNumber) || versionNumber <= 0) {
    return res.status(400).json({ ok: false, error: 'Invalid versionNumber.' });
  }
  try {
    const rc = requireRemoteConfig();
    const rolled = await rc.rollback(versionNumber);
    return res.json({
      ok: true,
      versionNumber: rolled.version?.versionNumber || null,
      updateTime: rolled.version?.updateTime || null,
    });
  } catch (err) {
    return sendError(res, err);
  }
});

app.get('/api/broadcast/history', (_req, res) => {
  return res.json({ ok: true, history: readBroadcastHistory() });
});

app.post('/api/broadcast', async (req, res) => {
  const topic = String(req.body?.topic ?? '').trim();
  const title = String(req.body?.title ?? '').trim();
  const body = String(req.body?.body ?? '').trim();
  const route = String(req.body?.route ?? '').trim();

  if (!ALLOWED_TOPICS.has(topic)) {
    return res.status(400).json({
      ok: false,
      error: `Invalid topic "${topic}". Allowed: all_users, hostel_boys, hostel_girls, day_scholars.`,
    });
  }
  if (!title || title.length > 80) {
    return res.status(400).json({ ok: false, error: 'Title is required (max 80 chars).' });
  }
  if (!body || body.length > 240) {
    return res.status(400).json({ ok: false, error: 'Message body is required (max 240 chars).' });
  }
  if (route && !ALLOWED_ROUTES.has(route)) {
    return res.status(400).json({ ok: false, error: `Route "${route}" is not allowlisted.` });
  }

  try {
    const messaging = requireMessaging();
    const messageId = await messaging.send({
      topic,
      notification: { title, body },
      data: route ? { route, title, body } : { title, body },
    });
    const entry = {
      id: messageId,
      topic,
      title,
      body,
      route: route || '',
      sentAt: new Date().toISOString(),
    };
    const history = appendBroadcastHistory(entry);
    return res.json({ ok: true, messageId, entry, history });
  } catch (err) {
    return sendError(res, err);
  }
});

// Serve built React SPA from the same local port (http://localhost:4174).
if (fs.existsSync(WEB_DIST_DIR)) {
  app.use(express.static(WEB_DIST_DIR));
  app.get('/{*splat}', (req, res, next) => {
    if (req.path.startsWith('/api/')) return next();
    return res.sendFile(path.join(WEB_DIST_DIR, 'index.html'));
  });
} else {
  app.get('/', (_req, res) => {
    res.type('text/plain').send('Unify Admin Panel frontend is not built yet. Run Start-Unify-Admin.bat or npm run build in tools/admin-panel/web.');
  });
}

app.listen(PORT, HOST, () => {
  const conn = getConnectionState();
  console.log(`[Unify Admin] Listening strictly on http://${HOST}:${PORT}`);
  console.log(
    conn.connected
      ? `[Unify Admin] Connected to Firebase project "${conn.projectId}" via ${conn.authSource}`
      : `[Unify Admin] Waiting for service account key at ${conn.serviceAccountPath}`,
  );
});
