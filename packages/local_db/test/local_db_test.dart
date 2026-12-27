import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';
import 'package:test/test.dart';

void main() {
  group('FieldCipher & Encrypted Backups', () {
    test('round-trips AES-256-GCM text and detects tampering', () async {
      final key = FieldCipher.generateRandomKey();
      final cipher = FieldCipher(key);
      final enc = await cipher.encryptText('sensitive student snapshot');
      expect(enc, isNot(contains('sensitive')));
      expect(await cipher.decryptText(enc), 'sensitive student snapshot');

      final other = FieldCipher(FieldCipher.generateRandomKey());
      await expectLater(() => other.decryptText(enc), throwsA(isA<Object>()));
    });

    test('round-trips .cuabak backup and rejects wrong passphrase', () async {
      final env = await FieldCipher.encryptBackup(
        plaintextJson: '{"hello":"cu"}',
        passphrase: 'strong-passphrase-123',
        iterations: 1000,
      );
      expect(
        await FieldCipher.decryptBackup(
          backupEnvelope: env,
          passphrase: 'strong-passphrase-123',
        ),
        '{"hello":"cu"}',
      );
      await expectLater(
        () => FieldCipher.decryptBackup(
          backupEnvelope: env,
          passphrase: 'wrong-passphrase',
        ),
        throwsA(isA<Object>()),
      );
    });
  });

  group('AcademicDatabase & SnapshotDiffEngine', () {
    test('stores encrypted snapshot, emits delta alerts, and handles CRUD', () async {
      final db = AcademicDatabase.openInMemory(
        FieldCipher(FieldCipher.generateRandomKey()),
      );
      addTearDown(db.close);

      final snap1 = AcademicSnapshot(
        portalId: 'cuims_mohali',
        fetchedAt: DateTime(2026, 12, 20),
        profile: const StudentProfile(uid: '23BCS1', name: 'Test Student'),
        attendance: const [
          SubjectAttendance(
            subjectCode: 'OS',
            subjectName: 'Operating Systems',
            delivered: 20,
            attended: 16,
          ),
        ],
        marks: const [
          SubjectMarks(
            subjectCode: 'OS',
            subjectName: 'Operating Systems',
            components: [
              MarkComponent(title: 'MST 1', obtained: 15, maxMarks: 20),
            ],
          ),
        ],
        notices: const [
          NoticeItem(id: '1', title: 'Old notice', body: 'b', date: '2026-12-19', category: 'Announcement'),
        ],
      );
      final firstAlerts = await db.saveSnapshot(snap1);
      expect(firstAlerts, isEmpty);

      final snap2 = AcademicSnapshot(
        portalId: 'cuims_mohali',
        fetchedAt: DateTime(2026, 12, 21),
        profile: snap1.profile,
        attendance: const [
          SubjectAttendance(
            subjectCode: 'OS',
            subjectName: 'Operating Systems',
            delivered: 21,
            attended: 16,
          ),
        ],
        marks: const [
          SubjectMarks(
            subjectCode: 'OS',
            subjectName: 'Operating Systems',
            components: [
              MarkComponent(title: 'MST 1', obtained: 17, maxMarks: 20),
            ],
          ),
        ],
        notices: const [
          NoticeItem(id: '1', title: 'Old notice', body: 'b', date: '2026-12-19', category: 'Announcement'),
          NoticeItem(id: '2', title: 'New MST notice', body: 'b', date: '2026-12-21', category: 'Important'),
        ],
      );
      final alerts = await db.saveSnapshot(snap2);
      expect(alerts.length, 3);
      expect(db.unreadAlertCount(), 3);
      db.markAllAlertsRead();
      expect(db.unreadAlertCount(), 0);

      final loaded = await db.loadSnapshot('cuims_mohali');
      expect(loaded?.attendance.first.delivered, 21);

      await db.upsertTask(
        const PlannerTask(
          id: 't1',
          title: 'OS Assignment 2',
          kind: 'Assignment',
          details: 'Chapter 4 virtual memory problems',
          subjectCode: 'OS',
          dueDateIso: '2027-01-05',
          createdAtIso: '2026-12-27T10:00:00Z',
        ),
      );
      final rawTitle = db.rawTaskTitleForTest('t1') ?? '';
      expect(rawTitle, isNot(contains('OS Assignment 2')));
      expect(FieldCipher.looksEncrypted(rawTitle), isTrue);
      final tasks = await db.listTasks();
      expect(tasks, hasLength(1));
      expect(tasks.first.title, 'OS Assignment 2');
      expect(tasks.first.details, 'Chapter 4 virtual memory problems');

      // Legacy plaintext rows remain readable without migration crash.
      db.insertLegacyPlaintextTaskForTest(
        const PlannerTask(
          id: 'legacy_1',
          title: 'Legacy Plaintext Task',
          kind: 'Note',
          createdAtIso: '2026-12-01T10:00:00Z',
        ),
      );
      final mixed = await db.listTasks();
      expect(mixed.any((t) => t.title == 'Legacy Plaintext Task'), isTrue);

      db.deleteTask('t1');
      db.deleteTask('legacy_1');
      expect(await db.listTasks(), isEmpty);

      db.savePreferences(const AppPreferences(targetAttendance: 80, hideCgpa: true));
      final p = db.loadPreferences();
      expect(p.targetAttendance, 80);
      expect(p.hideCgpa, isTrue);

      db.clearAccountData();
      expect(await db.loadSnapshot('cuims_mohali'), isNull);
      expect(await db.listAlerts(), isEmpty);
      expect(db.readNoticeIds(), isEmpty);
    });
  });
}
