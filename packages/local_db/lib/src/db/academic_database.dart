import 'dart:convert';
import 'package:portal_engine/portal_engine.dart';
import 'package:sqlite3/sqlite3.dart';
import '../crypto/field_cipher.dart';
import '../diff/snapshot_diff_engine.dart';
import '../models/planner_models.dart';

/// Encrypted local SQLite database for CU Pulse (WAL mode, versioned migrations).
/// Sensitive academic snapshots are authenticated AES-256-GCM encrypted using a
/// per-device random 256-bit key held exclusively in OS Keystore / Keychain.
class AcademicDatabase {
  AcademicDatabase._(this._db, this._cipher) {
    _migrate();
  }

  final Database _db;
  final FieldCipher _cipher;

  static AcademicDatabase openFile(String path, FieldCipher cipher) =>
      AcademicDatabase._(sqlite3.open(path), cipher);

  static AcademicDatabase openInMemory(FieldCipher cipher) =>
      AcademicDatabase._(sqlite3.openInMemory(), cipher);

  void close() => _db.dispose();

  void _migrate() {
    _db.execute('PRAGMA foreign_keys = ON;');
    _db.execute('PRAGMA journal_mode = WAL;');
    final version = _db.select('PRAGMA user_version;').first.columnAt(0) as int;
    if (version < 1) {
      _db.execute('''
        CREATE TABLE IF NOT EXISTS encrypted_snapshots (
          portal_id TEXT PRIMARY KEY,
          fetched_at_iso TEXT NOT NULL,
          cipher_json TEXT NOT NULL
        );

        CREATE TABLE IF NOT EXISTS planner_tasks (
          id TEXT PRIMARY KEY,
          title TEXT NOT NULL,
          kind TEXT NOT NULL,
          details TEXT NOT NULL DEFAULT '',
          subject_code TEXT NOT NULL DEFAULT '',
          due_date_iso TEXT,
          is_completed INTEGER NOT NULL DEFAULT 0,
          created_at_iso TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS idx_tasks_due ON planner_tasks(due_date_iso);

        CREATE TABLE IF NOT EXISTS change_alerts (
          id TEXT PRIMARY KEY,
          category TEXT NOT NULL,
          title TEXT NOT NULL,
          body TEXT NOT NULL,
          created_at_iso TEXT NOT NULL,
          is_read INTEGER NOT NULL DEFAULT 0
        );
        CREATE INDEX IF NOT EXISTS idx_alerts_created ON change_alerts(created_at_iso DESC);

        CREATE TABLE IF NOT EXISTS read_notices (
          notice_id TEXT PRIMARY KEY
        );

        CREATE TABLE IF NOT EXISTS app_preferences (
          key TEXT PRIMARY KEY,
          value_json TEXT NOT NULL
        );

        PRAGMA user_version = 1;
      ''');
    }
  }

  // --- Encrypted Academic Snapshot ---

  /// Saves [snapshot] encrypted with AES-256-GCM and emits delta alerts if a
  /// previous snapshot for the same portal already exists.
  Future<List<ChangeAlert>> saveSnapshot(AcademicSnapshot snapshot) async {
    final prev = await loadSnapshot(snapshot.portalId);
    final alerts = prev == null
        ? const <ChangeAlert>[]
        : SnapshotDiffEngine.diff(previous: prev, next: snapshot);

    final encrypted = await _cipher.encryptText(snapshot.toJsonString());
    _db.execute(
      '''
      INSERT INTO encrypted_snapshots (portal_id, fetched_at_iso, cipher_json)
      VALUES (?, ?, ?)
      ON CONFLICT(portal_id) DO UPDATE SET
        fetched_at_iso = excluded.fetched_at_iso,
        cipher_json = excluded.cipher_json;
      ''',
      [snapshot.portalId, snapshot.fetchedAt.toIso8601String(), encrypted],
    );

    if (alerts.isNotEmpty) {
      await addAlerts(alerts);
    }
    return alerts;
  }

  Future<AcademicSnapshot?> loadSnapshot(String portalId) async {
    final rows = _db.select(
      'SELECT cipher_json FROM encrypted_snapshots WHERE portal_id = ? LIMIT 1;',
      [portalId],
    );
    if (rows.isEmpty) return null;
    final raw = await _cipher.decryptText(rows.first['cipher_json'] as String);
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final feeRaw = j['feeSummary'];
    final hostelRaw = j['hostel'];
    return AcademicSnapshot(
      portalId: j['portalId'] as String? ?? portalId,
      fetchedAt:
          DateTime.tryParse(j['fetchedAt'] as String? ?? '') ?? DateTime.now(),
      profile: StudentProfile.fromJson(j['profile'] as Map<String, dynamic>),
      attendance: (j['attendance'] as List<dynamic>? ?? [])
          .map((e) => SubjectAttendance.fromJson(e as Map<String, dynamic>))
          .toList(),
      lectures: (j['lectures'] as List<dynamic>? ?? [])
          .map((e) => LectureEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      timetable: (j['timetable'] as List<dynamic>? ?? [])
          .map((e) => TimetableSlot.fromJson(e as Map<String, dynamic>))
          .toList(),
      marks: (j['marks'] as List<dynamic>? ?? [])
          .map((e) => SubjectMarks.fromJson(e as Map<String, dynamic>))
          .toList(),
      results: (j['results'] as List<dynamic>? ?? [])
          .map((e) => SemesterResult.fromJson(e as Map<String, dynamic>))
          .toList(),
      dateSheet: (j['dateSheet'] as List<dynamic>? ?? [])
          .map((e) => ExamScheduleEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      courses: (j['courses'] as List<dynamic>? ?? [])
          .map((e) => CourseInfo.fromJson(e as Map<String, dynamic>))
          .toList(),
      feeSummary: feeRaw is Map<String, dynamic>
          ? FeeSummary.fromJson(feeRaw)
          : null,
      leaves: (j['leaves'] as List<dynamic>? ?? [])
          .map((e) => LeaveRecord.fromJson(e as Map<String, dynamic>))
          .toList(),
      hostel: hostelRaw is Map<String, dynamic>
          ? HostelInfo.fromJson(hostelRaw)
          : null,
      notices: (j['notices'] as List<dynamic>? ?? [])
          .map((e) => NoticeItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      moocCoordinators: (j['moocCoordinators'] as List<dynamic>? ?? [])
          .map((e) => MoocCoordinator.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  void deleteSnapshot(String portalId) {
    _db.execute(
      'DELETE FROM encrypted_snapshots WHERE portal_id = ?;',
      [portalId],
    );
  }

  // --- Offline Planner (Homework / Assignments / Notes / Reminders) ---

  Future<void> upsertTask(PlannerTask task) async {
    final encTitle = await _cipher.encryptText(task.title);
    final encDetails = task.details.isEmpty
        ? ''
        : await _cipher.encryptText(task.details);
    _db.execute(
      '''
      INSERT INTO planner_tasks
        (id, title, kind, details, subject_code, due_date_iso, is_completed, created_at_iso)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(id) DO UPDATE SET
        title = excluded.title,
        kind = excluded.kind,
        details = excluded.details,
        subject_code = excluded.subject_code,
        due_date_iso = excluded.due_date_iso,
        is_completed = excluded.is_completed;
      ''',
      [
        task.id,
        encTitle,
        task.kind,
        encDetails,
        task.subjectCode,
        task.dueDateIso,
        task.isCompleted ? 1 : 0,
        task.createdAtIso,
      ],
    );
  }

  Future<List<PlannerTask>> listTasks() async {
    final rows = _db.select(
      "SELECT * FROM planner_tasks ORDER BY is_completed ASC, COALESCE(due_date_iso, '9999') ASC, created_at_iso DESC;",
    );
    final out = <PlannerTask>[];
    for (final r in rows) {
      final rawTitle = r['title'] as String;
      final rawDetails = r['details'] as String;
      out.add(
        PlannerTask(
          id: r['id'] as String,
          title: await _cipher.decryptOrPlaintext(rawTitle),
          kind: r['kind'] as String,
          details: rawDetails.isEmpty
              ? ''
              : await _cipher.decryptOrPlaintext(rawDetails),
          subjectCode: r['subject_code'] as String,
          dueDateIso: r['due_date_iso'] as String?,
          isCompleted: (r['is_completed'] as int) == 1,
          createdAtIso: r['created_at_iso'] as String,
        ),
      );
    }
    return out;
  }

  void deleteTask(String id) {
    _db.execute('DELETE FROM planner_tasks WHERE id = ?;', [id]);
  }

  // --- Delta Change Alerts ---

  Future<void> addAlerts(List<ChangeAlert> alerts) async {
    for (final a in alerts) {
      final encTitle = await _cipher.encryptText(a.title);
      final encBody = await _cipher.encryptText(a.body);
      _db.execute(
        '''
        INSERT OR REPLACE INTO change_alerts
          (id, category, title, body, created_at_iso, is_read)
        VALUES (?, ?, ?, ?, ?, ?);
        ''',
        [a.id, a.category, encTitle, encBody, a.createdAtIso, a.isRead ? 1 : 0],
      );
    }
  }

  Future<List<ChangeAlert>> listAlerts({int limit = 60}) async {
    final rows = _db.select(
      'SELECT * FROM change_alerts ORDER BY created_at_iso DESC LIMIT ?;',
      [limit],
    );
    final out = <ChangeAlert>[];
    for (final r in rows) {
      out.add(
        ChangeAlert(
          id: r['id'] as String,
          category: r['category'] as String,
          title: await _cipher.decryptOrPlaintext(r['title'] as String),
          body: await _cipher.decryptOrPlaintext(r['body'] as String),
          createdAtIso: r['created_at_iso'] as String,
          isRead: (r['is_read'] as int) == 1,
        ),
      );
    }
    return out;
  }

  /// Inserts a raw row without encrypting (exposed solely for legacy migration tests).
  void insertLegacyPlaintextTaskForTest(PlannerTask task) {
    _db.execute(
      '''
      INSERT INTO planner_tasks
        (id, title, kind, details, subject_code, due_date_iso, is_completed, created_at_iso)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?);
      ''',
      [
        task.id,
        task.title,
        task.kind,
        task.details,
        task.subjectCode,
        task.dueDateIso,
        task.isCompleted ? 1 : 0,
        task.createdAtIso,
      ],
    );
  }

  String? rawTaskTitleForTest(String id) {
    final rows = _db.select('SELECT title FROM planner_tasks WHERE id = ?;', [id]);
    return rows.isEmpty ? null : rows.first['title'] as String;
  }

  int unreadAlertCount() {
    final rows = _db.select(
      'SELECT COUNT(*) AS cnt FROM change_alerts WHERE is_read = 0;',
    );
    return rows.first['cnt'] as int;
  }

  void markAllAlertsRead() {
    _db.execute('UPDATE change_alerts SET is_read = 1;');
  }

  void clearAlerts() {
    _db.execute('DELETE FROM change_alerts;');
  }

  // --- Read Notices ---

  void markNoticeRead(String noticeId) {
    _db.execute(
      'INSERT OR IGNORE INTO read_notices (notice_id) VALUES (?);',
      [noticeId],
    );
  }

  Set<String> readNoticeIds() {
    final rows = _db.select('SELECT notice_id FROM read_notices;');
    return rows.map((r) => r['notice_id'] as String).toSet();
  }

  // --- Preferences ---

  void savePreferences(AppPreferences prefs) {
    _db.execute(
      '''
      INSERT INTO app_preferences (key, value_json)
      VALUES ('default', ?)
      ON CONFLICT(key) DO UPDATE SET value_json = excluded.value_json;
      ''',
      [jsonEncode(prefs.toJson())],
    );
  }

  AppPreferences loadPreferences() {
    final rows = _db.select(
      "SELECT value_json FROM app_preferences WHERE key = 'default' LIMIT 1;",
    );
    if (rows.isEmpty) return const AppPreferences();
    return AppPreferences.fromJson(
      jsonDecode(rows.first['value_json'] as String) as Map<String, dynamic>,
    );
  }

  // --- Portable Encrypted Backup (.cuabak) ---

  Future<String> exportEncryptedBackup({
    required String passphrase,
    required String portalId,
  }) async {
    final snap = await loadSnapshot(portalId);
    final tasks = await listTasks();
    final payload = jsonEncode({
      'exportedAt': DateTime.now().toIso8601String(),
      'preferences': loadPreferences().toJson(),
      'tasks': tasks.map((t) => t.toJson()).toList(),
      'snapshot': snap?.toJson(),
    });
    return FieldCipher.encryptBackup(
      plaintextJson: payload,
      passphrase: passphrase,
    );
  }

  Future<void> importEncryptedBackup({
    required String backupEnvelope,
    required String passphrase,
  }) async {
    final raw = await FieldCipher.decryptBackup(
      backupEnvelope: backupEnvelope,
      passphrase: passphrase,
    );
    final map = jsonDecode(raw) as Map<String, dynamic>;
    final prefsRaw = map['preferences'];
    if (prefsRaw is Map<String, dynamic>) {
      savePreferences(AppPreferences.fromJson(prefsRaw));
    }
    final tasksRaw = map['tasks'];
    if (tasksRaw is List<dynamic>) {
      for (final item in tasksRaw) {
        if (item is Map<String, dynamic>) {
          await upsertTask(PlannerTask.fromJson(item));
        }
      }
    }
  }

  /// Clears student-scoped cached records on sign-out so the next account on
  /// a shared device never inherits previous snapshots, alerts, or read state.
  void clearAccountData() {
    _db.execute('DELETE FROM encrypted_snapshots;');
    _db.execute('DELETE FROM change_alerts;');
    _db.execute('DELETE FROM read_notices;');
  }

  void wipeAll() {
    clearAccountData();
    _db.execute('DELETE FROM planner_tasks;');
    _db.execute('DELETE FROM app_preferences;');
  }
}
