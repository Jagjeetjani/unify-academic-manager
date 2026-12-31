import 'dart:io';
import 'dart:typed_data';
import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/services/secure_credentials.dart';
import 'package:cu_pulse/core/services/session_results_cache.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/academics/academics_page.dart';
import 'package:cu_pulse/features/academics/result_merger.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';

class _MemoryCreds extends SecureCredentialsStore {
  @override
  Future<void> clearCuimsCredentials() async {}

  @override
  Future<void> clearSessionCookies() async {}
}

class _SeededAppController extends AppController {
  _SeededAppController({
    required AppState initialState,
    super.database,
    super.credentialsStore,
    super.sessionResultsCache,
  }) {
    state = initialState;
  }
}

void main() {
  final sem1Final = const SemesterResult(
    semester: 'Sem 1',
    session: '',
    sgpa: 8.00,
    cgpa: 8.00,
    subjects: [
      SubjectGrade(
        subjectCode: '25CSH-101',
        subjectName: 'Programming in C',
        credits: 4,
        grade: 'A',
      ),
    ],
  );
  final sem2Final = const SemesterResult(
    semester: 'Sem 2',
    session: '',
    sgpa: 8.50,
    cgpa: 8.25,
    subjects: [
      SubjectGrade(
        subjectCode: '25CSH-102',
        subjectName: 'Data Structures',
        credits: 4,
        grade: 'A',
      ),
    ],
  );
  final sem2SessionRegular = SessionResultEntry(
    session: 'May-2026',
    category: 'Regular',
    semester: 'Sem 2',
    sgpa: 8.40,
    subjects: const [
      SubjectGrade(
        subjectCode: '25CSH102',
        subjectName: 'Data Structures',
        credits: 4,
        grade: 'A',
        internalMarks: 52.0,
        externalMarks: 31.5,
      ),
    ],
    fetchedAt: DateTime(2026, 6, 1),
  );
  final sem3SessionRegular = SessionResultEntry(
    session: 'Dec-2026',
    category: 'Regular',
    semester: 'Sem 3',
    sgpa: null,
    estimatedSgpa: 9.5,
    subjects: const [
      SubjectGrade(
        subjectCode: '25CSH-201',
        subjectName: 'Algorithms',
        credits: 4,
        grade: 'A+',
        internalMarks: 71.43,
        externalMarks: 19.58,
      ),
      SubjectGrade(
        subjectCode: '25CSH-202',
        subjectName: 'Operating Systems',
        credits: 4,
        grade: 'A',
        internalMarks: 60.0,
        externalMarks: 18.0,
      ),
    ],
    fetchedAt: DateTime(2026, 12, 31),
  );
  final sem1Reappear = SessionResultEntry(
    session: 'Dec-2026',
    category: 'Reappear',
    semester: 'Sem 1',
    sgpa: 9.0,
    subjects: const [
      SubjectGrade(
        subjectCode: '25CSH-101',
        subjectName: 'Programming in C',
        credits: 4,
        grade: 'A',
        internalMarks: 48.0,
        externalMarks: 29.0,
      ),
    ],
    fetchedAt: DateTime(2026, 12, 31),
  );

  group('ResultMerger', () {
    test('blends unmerged semester, enriches Final with Int/Ext, keeps Reappear distinct', () {
      final merged = ResultMerger.merge(
        finalResults: [sem1Final, sem2Final],
        sessionResults: [sem2SessionRegular, sem3SessionRegular, sem1Reappear],
      );

      // Overview sorted descending: Sem 3 (Session) -> Sem 2 (Final enriched) -> Sem 1 (Final)
      expect(
        merged.overviewSemesters.map((e) => e.semester).toList(),
        equals(['Sem 3', 'Sem 2', 'Sem 1']),
      );
      expect(merged.overviewSemesters[0].isUnmergedSession, isTrue);
      expect(merged.overviewSemesters[0].sessionTag, equals('Session · Dec-2026'));
      expect(merged.overviewSemesters[0].isEstimatedSgpa, isTrue);
      expect(merged.overviewSemesters[0].estimatedSgpa, equals(9.5));

      // Final Sem 2 keeps authoritative SGPA (8.50, not 8.40) while receiving Int/Ext marks
      final mergedSem2 = merged.overviewSemesters[1];
      expect(mergedSem2.isUnmergedSession, isFalse);
      expect(mergedSem2.officialSgpa, equals(8.50));
      expect(mergedSem2.subjects.first.internalMarks, equals(52.0));
      expect(mergedSem2.subjects.first.externalMarks, equals(31.5));

      // Reappear stays distinct without overwriting Final Sem 1 (8.00)
      expect(merged.overviewSemesters[2].officialSgpa, equals(8.00));
      expect(merged.hasReappear, isTrue);
      expect(merged.reappearSessions, hasLength(1));
      expect(merged.reappearSessions.first.category, equals('Reappear'));

      // Official CGPA stays 8.25; Est. CGPA weights Sem 1 (8.00*4) + Sem 2 (8.50*4) + Sem 3 (9.50*8) = 142 / 16 = 8.88
      expect(merged.officialCgpa, equals(8.25));
      expect(merged.estimatedCgpa, equals(8.88));
      expect(merged.newestUnmergedSemesterLabel, equals('Sem 3'));
      expect(merged.totalCredits, equals(16.0));
    });
  });

  group('SessionResultsCache & signOut wipe', () {
    test('persists, merges, and wipes .unify_session_results.json on signOut', () async {
      final tmpDir = await Directory.systemTemp.createTemp('unify_sess_res_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final cache = SessionResultsCache()..attachDocumentsDirectory(tmpDir.path);
      final saved = await cache.mergeAndSave(const [], [sem2SessionRegular]);
      expect(saved, hasLength(1));
      final updated = await cache.mergeAndSave(saved, [sem3SessionRegular, sem1Reappear]);
      expect(updated, hasLength(3));
      expect(await cache.file!.exists(), isTrue);

      final loaded = await cache.load();
      expect(loaded, hasLength(3));

      final db = AcademicDatabase.openInMemory(
        FieldCipher(Uint8List.fromList(List<int>.generate(32, (i) => i + 1))),
      );
      addTearDown(db.close);
      final controller = _SeededAppController(
        database: db,
        credentialsStore: _MemoryCreds(),
        sessionResultsCache: cache,
        initialState: AppState(
          isInitialized: true,
          snapshot: AcademicSnapshot(
            portalId: 'cuims_mohali',
            fetchedAt: DateTime(2026, 12, 31),
            profile: const StudentProfile(uid: 'TEST001', name: 'Test Student'),
            results: [sem1Final, sem2Final],
          ),
          sessionResults: loaded,
        ),
      );

      await controller.signOut();
      expect(await cache.file!.exists(), isFalse);
      expect(controller.state.sessionResults, isEmpty);
    });

    test('deduplicates phantom Reappear/Summer/Backlog echoes by contentFingerprint on load and merge', () async {
      final tmpDir = await Directory.systemTemp.createTemp('unify_sess_dedup_');
      addTearDown(() async {
        if (await tmpDir.exists()) await tmpDir.delete(recursive: true);
      });

      final phantomReappear = sem3SessionRegular.copyWith(
        session: 'Aug-2026',
        category: 'ReappearGoldenChance',
      );
      final phantomSummer = sem3SessionRegular.copyWith(
        session: 'July-2026',
        category: 'Summer',
      );
      final phantomBacklog = sem3SessionRegular.copyWith(
        session: 'May-2026',
        category: 'RegularBacklog',
      );

      expect(phantomReappear.contentFingerprint, equals(sem3SessionRegular.contentFingerprint));
      expect(phantomSummer.contentFingerprint, equals(sem3SessionRegular.contentFingerprint));
      expect(phantomBacklog.contentFingerprint, equals(sem3SessionRegular.contentFingerprint));

      final cache = SessionResultsCache()..attachDocumentsDirectory(tmpDir.path);
      // Write raw un-deduplicated entries simulating an older cached file.
      await cache.save([
        phantomReappear,
        phantomSummer,
        phantomBacklog,
        sem3SessionRegular,
        sem2SessionRegular,
      ]);

      final loaded = await cache.load();
      expect(loaded, hasLength(2));
      expect(loaded.every((e) => e.isRegular), isTrue);
      expect(loaded.any((e) => e.category == 'ReappearGoldenChance'), isFalse);
      expect(loaded.any((e) => e.category == 'Summer'), isFalse);
      expect(loaded.any((e) => e.category == 'RegularBacklog'), isFalse);

      final merged = ResultMerger.merge(
        finalResults: [sem1Final, sem2Final],
        sessionResults: [
          phantomReappear,
          phantomSummer,
          phantomBacklog,
          sem3SessionRegular,
          sem2SessionRegular,
        ],
      );
      expect(merged.allSessions, hasLength(2));
      expect(merged.hasReappear, isFalse);
      expect(merged.reappearSessions, isEmpty);
    });
  });

  group('AcademicsPage Results UI', () {
    Widget buildHarness(List<SessionResultEntry> sessions, {bool hideCgpa = false}) {
      final snap = AcademicSnapshot(
        portalId: 'cuims_mohali',
        fetchedAt: DateTime(2026, 12, 31),
        profile: const StudentProfile(uid: 'TEST001', name: 'Test Student'),
        results: [sem1Final, sem2Final],
      );
      final controller = _SeededAppController(
        credentialsStore: _MemoryCreds(),
        initialState: AppState(
          isInitialized: true,
          snapshot: snap,
          sessionResults: sessions,
          preferences: AppPreferences(hideCgpa: hideCgpa),
        ),
      );
      return ProviderScope(
        overrides: [
          appControllerProvider.overrideWith((_) => controller),
        ],
        child: MaterialApp(
          theme: CuTheme.light(),
          home: const MediaQuery(
            data: MediaQueryData(
              size: Size(360, 800),
              disableAnimations: true,
            ),
            child: AcademicsPage(initialTab: 'results'),
          ),
        ),
      );
    }

    testWidgets('shows Overview/Sessions switcher, Est. SGPA badge, Int/Ext marks, hides Reappear when empty',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(buildHarness([sem2SessionRegular, sem3SessionRegular]));
      await tester.pumpAndSettle();

      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Sessions'), findsOneWidget);
      expect(find.text('Reappear'), findsNothing);
      expect(find.text('Scan All Sessions'), findsOneWidget);
      expect(find.text('Sem 3 Declared · Est. CGPA 8.88'), findsOneWidget);
      expect(find.text('Session · Dec-2026'), findsOneWidget);
      expect(find.text('Est. SGPA 9.50'), findsOneWidget);
      expect(find.text('Int: 71.43 · Ext: 19.58'), findsOneWidget);

      await tester.tap(find.text('Sessions'));
      await tester.pumpAndSettle();
      expect(find.text('DEC-2026 · REGULAR'), findsOneWidget);
      expect(find.text('MAY-2026 · REGULAR'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('shows Reappear tab when reappear records exist and masks Int/Ext under privacy toggle',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        buildHarness([sem2SessionRegular, sem3SessionRegular, sem1Reappear], hideCgpa: true),
      );
      await tester.pumpAndSettle();

      expect(find.text('Reappear'), findsOneWidget);
      expect(find.text('Int: •• · Ext: ••'), findsWidgets);
      expect(find.text('Int: 71.43 · Ext: 19.58'), findsNothing);

      await tester.tap(find.text('Reappear'));
      await tester.pumpAndSettle();
      expect(find.text('DEC-2026 · REAPPEAR'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('hides Reappear tab when cached entries are phantom clones of Regular',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final phantomClone = sem3SessionRegular.copyWith(
        session: 'Aug-2026',
        category: 'ReappearGoldenChance',
      );
      await tester.pumpWidget(
        buildHarness([sem2SessionRegular, sem3SessionRegular, phantomClone]),
      );
      await tester.pumpAndSettle();

      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Sessions'), findsOneWidget);
      expect(find.text('Reappear'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
