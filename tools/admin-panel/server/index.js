import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import express from 'express';
import {
  ALLOWED_ROUTES,
  ALLOWED_TOPICS,
  PROJECT_ID,
  REMOTE_CONFIG_KEYS,
  REPO_ROOT,
  appendBroadcastHistory,
  getAdminAccessToken,
  getConnectionState,
  initFirebaseAdmin,
  readBroadcastHistory,
  requireFirestore,
  requireMessaging,
  requireRemoteConfig,
  safeParseJson,
  sha256File,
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
    const list = await rc.listVersions({ pageSize: 20 });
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

async function handleSendFcm(req, res) {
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
      messageId,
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
}

app.get('/api/broadcast/history', (_req, res) => {
  return res.json({ ok: true, history: readBroadcastHistory() });
});

app.get('/api/fcm/history', (_req, res) => {
  return res.json({ ok: true, history: readBroadcastHistory() });
});

app.post('/api/broadcast', handleSendFcm);
app.post('/api/fcm/send', handleSendFcm);

function ymdOffsetDays(offsetDays = 0) {
  const dt = new Date(Date.now() + offsetDays * 86_400_000);
  const y = dt.getFullYear();
  const m = String(dt.getMonth() + 1).padStart(2, '0');
  const d = String(dt.getDate()).padStart(2, '0');
  return `${y}-${m}-${d}`;
}

// 1. Live Spark Free Plan Stats (.count() aggregations + capped version tally)
app.get('/api/stats', async (_req, res) => {
  try {
    const db = requireFirestore();
    const today = ymdOffsetDays(0);
    const weekAgo = ymdOffsetDays(-6);
    const now = new Date();

    const pingsCol = db.collection('app_pings');
    const duosCol = db.collection('duos');
    const linksCol = db.collection('duo_links');
    const codesCol = db.collection('duo_codes');
    const feedbackCol = db.collection('feedback');

    const [
      totalInstallsSnap,
      dauSnap,
      wauSnap,
      androidSnap,
      iosSnap,
      activeDuosSnap,
      linkedUsersSnap,
      activeCodesSnap,
      expiredCodesSnap,
      openFeedbackSnap,
      recentPingsSnap,
    ] = await Promise.all([
      pingsCol.count().get(),
      pingsCol.where('lastSeenDate', '==', today).count().get(),
      pingsCol.where('lastSeenDate', '>=', weekAgo).count().get(),
      pingsCol.where('platform', '==', 'android').count().get(),
      pingsCol.where('platform', '==', 'ios').count().get(),
      duosCol.count().get(),
      linksCol.count().get(),
      codesCol.where('expiresAt', '>', now).count().get(),
      codesCol.where('expiresAt', '<=', now).count().get(),
      feedbackCol.where('status', '==', 'open').count().get(),
      pingsCol.orderBy('updatedAt', 'desc').limit(250).select('appVersion').get(),
    ]);

    const versionCounts = {};
    for (const doc of recentPingsSnap.docs) {
      const v = String(doc.get('appVersion') || 'unknown').trim() || 'unknown';
      versionCounts[v] = (versionCounts[v] || 0) + 1;
    }
    const versionBreakdown = Object.entries(versionCounts)
      .map(([version, count]) => ({ version, count }))
      .sort((a, b) => b.count - a.count)
      .slice(0, 8);

    return res.json({
      ok: true,
      totalInstalls: totalInstallsSnap.data().count,
      dau: dauSnap.data().count,
      wau: wauSnap.data().count,
      androidCount: androidSnap.data().count,
      iosCount: iosSnap.data().count,
      activeDuos: activeDuosSnap.data().count,
      linkedUsers: linkedUsersSnap.data().count,
      activePairCodes: activeCodesSnap.data().count,
      expiredPairCodes: expiredCodesSnap.data().count,
      openFeedbackCount: openFeedbackSnap.data().count,
      versionBreakdown,
      versionSampleSize: recentPingsSnap.size,
      checkedAt: new Date().toISOString(),
    });
  } catch (err) {
    return sendError(res, err);
  }
});

// 2. Batch cleanup expired Duo pair codes
app.post('/api/duo/cleanup-codes', async (_req, res) => {
  try {
    const db = requireFirestore();
    const snap = await db
      .collection('duo_codes')
      .where('expiresAt', '<=', new Date())
      .limit(450)
      .get();
    if (snap.empty) {
      return res.json({ ok: true, deletedCount: 0 });
    }
    const batch = db.batch();
    for (const doc of snap.docs) {
      batch.delete(doc.ref);
    }
    await batch.commit();
    return res.json({ ok: true, deletedCount: snap.size });
  } catch (err) {
    return sendError(res, err);
  }
});

// 3. Crashlytics REST API probe with graceful Console deep-link fallback
app.get('/api/crashes', async (_req, res) => {
  const consoleUrl = `https://console.firebase.google.com/project/${PROJECT_ID}/crashlytics`;
  try {
    const token = await getAdminAccessToken();
    const url = `https://firebasecrashlytics.googleapis.com/v1alpha/projects/${PROJECT_ID}/apps/-/issues?pageSize=25`;
    const r = await fetch(url, {
      headers: { Authorization: `Bearer ${token}`, Accept: 'application/json' },
      signal: AbortSignal.timeout(7000),
    });
    if (!r.ok) {
      const text = await r.text().catch(() => '');
      return res.json({
        ok: true,
        available: false,
        statusCode: r.status,
        reason:
          r.status === 403 || r.status === 404
            ? 'Crashlytics REST API is not enabled for this service account or project.'
            : `Crashlytics REST API returned HTTP ${r.status}.`,
        detail: text.slice(0, 180),
        issues: [],
        consoleUrl,
      });
    }
    const data = await r.json();
    return res.json({
      ok: true,
      available: true,
      issues: Array.isArray(data.issues) ? data.issues : [],
      consoleUrl,
    });
  } catch (err) {
    return res.json({
      ok: true,
      available: false,
      reason: err instanceof Error ? err.message : 'Unable to reach Crashlytics REST API.',
      issues: [],
      consoleUrl,
    });
  }
});

// 4. CUIMS live uptime & latency probe (5s timeout)
app.get('/api/cuims-health', async (_req, res) => {
  const started = Date.now();
  const checkedAt = new Date().toISOString();
  try {
    const response = await fetch('https://students.cuchd.in', {
      method: 'GET',
      redirect: 'follow',
      signal: AbortSignal.timeout(5000),
      headers: { 'User-Agent': 'Unify-Admin-HealthProbe/1.0' },
    });
    return res.json({
      ok: response.status >= 200 && response.status < 500,
      statusCode: response.status,
      latencyMs: Date.now() - started,
      checkedAt,
    });
  } catch (err) {
    return res.json({
      ok: false,
      statusCode: 0,
      latencyMs: Date.now() - started,
      checkedAt,
      error: err instanceof Error ? err.message : 'Timeout or unreachable',
    });
  }
});

// 5. Student Feedback Inbox (read & resolve via Admin SDK)
app.get('/api/feedback', async (_req, res) => {
  try {
    const db = requireFirestore();
    const snap = await db
      .collection('feedback')
      .orderBy('createdAt', 'desc')
      .limit(100)
      .get();
    const items = snap.docs.map((doc) => {
      const d = doc.data() || {};
      const createdAt =
        d.createdAt && typeof d.createdAt.toDate === 'function'
          ? d.createdAt.toDate().toISOString()
          : (typeof d.createdAt === 'string' ? d.createdAt : '');
      return {
        id: doc.id,
        category: String(d.category || 'other'),
        message: String(d.message || ''),
        platform: String(d.platform || 'android'),
        appVersion: String(d.appVersion || '1.0.0'),
        status: d.status === 'resolved' ? 'resolved' : 'open',
        createdAt,
      };
    });
    return res.json({ ok: true, items });
  } catch (err) {
    return sendError(res, err);
  }
});

app.patch('/api/feedback/:id', async (req, res) => {
  const id = String(req.params.id || '').trim();
  const status = String(req.body?.status || '').trim();
  if (!id || id.includes('/')) {
    return res.status(400).json({ ok: false, error: 'Invalid feedback id.' });
  }
  if (status !== 'open' && status !== 'resolved') {
    return res.status(400).json({ ok: false, error: 'Status must be "open" or "resolved".' });
  }
  try {
    const db = requireFirestore();
    await db.collection('feedback').doc(id).update({ status });
    return res.json({ ok: true, id, status });
  } catch (err) {
    return sendError(res, err);
  }
});

// 6. Sync live Remote Config JSONs to both config/ and apps/mobile/assets/
app.post('/api/sync-repo', async (_req, res) => {
  try {
    const rc = requireRemoteConfig();
    const template = await rc.getTemplate();
    const params = template.parameters || {};
    const targets = [
      { key: 'mess_menu_json', file: 'mess_menu.json' },
      { key: 'campus_contacts_json', file: 'campus_contacts.json' },
      { key: 'academic_calendar_json', file: 'academic_calendar.json' },
    ];
    const results = [];
    for (const t of targets) {
      const raw = params[t.key]?.defaultValue?.value;
      const parsed = safeParseJson(raw, null);
      if (!parsed || typeof parsed !== 'object') {
        results.push({ file: t.file, key: t.key, synced: false, error: 'Missing or invalid live JSON' });
        continue;
      }
      const formatted = `${JSON.stringify(parsed, null, 2)}\n`;
      const cfgPath = path.join(REPO_ROOT, 'config', t.file);
      const assetPath = path.join(REPO_ROOT, 'apps', 'mobile', 'assets', t.file);
      fs.writeFileSync(cfgPath, formatted, 'utf8');
      fs.writeFileSync(assetPath, formatted, 'utf8');
      const h1 = sha256File(cfgPath);
      const h2 = sha256File(assetPath);
      results.push({
        file: t.file,
        key: t.key,
        synced: true,
        parity: h1 === h2,
        sha256: h1,
      });
    }
    return res.json({ ok: true, results });
  } catch (err) {
    return sendError(res, err);
  }
});

// 7. Local APK & IPA build artifact inspector
app.get('/api/builds', (_req, res) => {
  const describe = (relPath, label, platform) => {
    const full = path.join(REPO_ROOT, relPath);
    if (!fs.existsSync(full)) {
      return { label, platform, relPath, exists: false, sizeBytes: 0, updatedAt: null, sha256: null };
    }
    const stat = fs.statSync(full);
    return {
      label,
      platform,
      relPath,
      exists: true,
      sizeBytes: stat.size,
      updatedAt: stat.mtime.toISOString(),
      sha256: sha256File(full),
    };
  };
  return res.json({
    ok: true,
    android: describe('build/android_apk/Unify-tester-arm64.apk', 'Android Slim Tester APK (arm64-v8a)', 'android'),
    ios: describe('build/ios_ipa/Unify-unsigned.ipa', 'iOS Unsigned Tester IPA', 'ios'),
  });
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
