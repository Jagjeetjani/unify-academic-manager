import 'dart:io';
import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/services/duo_engine.dart';
import 'package:cu_pulse/core/services/duo_service.dart';
import 'package:cu_pulse/core/services/widget_deep_link.dart';
import 'package:cu_pulse/core/services/widget_snapshot_builder.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/duo/campus_ping_sheet.dart';
import 'package:cu_pulse/features/duo/duo_focus_sheet.dart';
import 'package:cu_pulse/features/duo/duo_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:path/path.dart' as p;
import 'package:portal_engine/portal_engine.dart';

class _FakeV2Backend implements DuoRemoteBackend {
  DuoPing? lastPing;
  DuoFocusSession? lastFocus;
  int pingWrites = 0;
  int focusWrites = 0;
  DuoRemoteDoc? currentDoc;

  @override
  Future<DuoRemoteLink?> getLink(String userKey) async =>
      currentDoc == null ? null : DuoRemoteLink(duoId: currentDoc!.duoId, partnerKey: 'partner');

  @override
  Future<DuoRemoteDoc?> getDuo(String duoId) async => currentDoc;

  @override
  Future<void> updateMemberInDuo(String duoId, String userKey, DuoMemberProfile profile) async {}

  @override
  Future<void> updateLatestPing(String duoId, DuoPing ping) async {
    pingWrites++;
    lastPing = ping;
  }

  @override
  Future<void> updateFocusSession(String duoId, DuoFocusSession session) async {
    focusWrites++;
    lastFocus = session;
  }

  @override
  Stream<DuoRemoteDoc?>? watchDuo(String duoId) => null;

  @override
  Future<DuoPairingCode> createPairCode(String userKey, DuoMemberProfile profile) async =>
      DuoPairingCode(code: '111111', expiresAt: DateTime.now().add(const Duration(minutes: 10)));

  @override
  Future<DuoRemoteDoc> redeemPairCode(String code, String myKey, DuoMemberProfile myProfile) async =>
      throw UnimplementedError();

  @override
  Future<void> unlinkDuo(String myKey) async {}
}

class _SeededDuoController extends AppController {
  _SeededDuoController(AppState initial) {
    state = initial;
  }

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  void startDuoRealtimeWatch() {}

  @override
  void stopDuoRealtimeWatch() {}
}

void main() {
  final myKey = computeUserKey('25BCS00001');
  final partnerKey = computeUserKey('25BCS00002');
  final baseNow = DateTime(2027, 1, 2, 10, 30);

  group('Duo v2 privacy stripping', () {
    test('omits unshared attendance, marks, datesheet & timetable completely from Firestore map', () {
      const att = DuoAttendanceSummary(
        overallPct: 82.4,
        atRiskCount: 1,
        subjects: [
          DuoSharedSubjectAttendance(
            code: '25CSH-201',
            name: 'DBMS',
            pct: 74.2,
            attended: 23,
            delivered: 31,
          ),
        ],
      );
      const marks = DuoMarksSummary(
        cgpa: 8.42,
        latestSgpa: 8.65,
        latestSem: 'Sem 3',
        subjects: [
          DuoSharedSubjectMark(code: '25CSH-201', name: 'DBMS', internal: '34/40', grade: 'A'),
        ],
      );
      const ds = DuoDatesheetSummary(
        upcoming: [
          DuoSharedExam(code: '25CSH-201', name: 'DBMS', date: '2027-04-12', slot: 'Morning'),
        ],
      );
      const slot = DuoSlot(
        weekday: 1,
        startMin: 570,
        endMin: 630,
        label: 'DBMS',
        isLab: false,
        room: 'C1-208',
      );

      // Default sharing: schedule=true, attendance/marks/datesheet=false.
      final defaultProfile = DuoMemberProfile.build(
        userKey: myKey,
        nickname: 'Alex',
        stayMode: 'H',
        shareRooms: true,
        rawSlots: const [slot],
        sharing: const DuoSharingPrefs(),
        attendanceSummary: att,
        marksSummary: marks,
        datesheetSummary: ds,
      );
      final defaultMap = defaultProfile.toFirestoreMap(updatedAtValue: 'TS');
      expect(defaultMap.containsKey('attendanceSummary'), isFalse);
      expect(defaultMap.containsKey('marksSummary'), isFalse);
      expect(defaultMap.containsKey('datesheetSummary'), isFalse);
      expect((defaultMap['slots'] as List), hasLength(1));

      // Disable schedule too: slots list must be empty & shareRooms=false.
      final lockedAll = DuoMemberProfile.build(
        userKey: myKey,
        nickname: 'Alex',
        stayMode: 'H',
        shareRooms: true,
        rawSlots: const [slot],
        sharing: const DuoSharingPrefs(schedule: false),
        attendanceSummary: att,
        marksSummary: marks,
        datesheetSummary: ds,
      );
      final lockedMap = lockedAll.toFirestoreMap(updatedAtValue: 'TS');
      expect((lockedMap['slots'] as List), isEmpty);
      expect(lockedMap['shareRooms'], isFalse);

      // Enable all: summaries serialize and survive round-trip.
      final openAll = DuoMemberProfile.build(
        userKey: myKey,
        nickname: 'Alex',
        stayMode: 'H',
        shareRooms: true,
        rawSlots: const [slot],
        sharing: const DuoSharingPrefs(
          schedule: true,
          attendance: true,
          marks: true,
          datesheet: true,
        ),
        attendanceSummary: att,
        marksSummary: marks,
        datesheetSummary: ds,
      );
      final openMap = openAll.toFirestoreMap(updatedAtValue: 'TS');
      expect(openMap.containsKey('attendanceSummary'), isTrue);
      expect(openMap.containsKey('marksSummary'), isTrue);
      expect(openMap.containsKey('datesheetSummary'), isTrue);
      final parsed = DuoMemberProfile.fromMap(openMap, userKey: myKey);
      expect(parsed.attendanceSummary?.overallPct, 82.4);
      expect(parsed.marksSummary?.cgpa, 8.42);
      expect(parsed.datesheetSummary?.upcoming.first.slot, 'Morning');
    });
  });

  group('Duo v2 Ping cooldown & Focus countdown math', () {
    test('enforces 30s outgoing cooldown on Campus Pings', () async {
      final tmpDir = await Directory.systemTemp.createTemp('duo_ping_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final backend = _FakeV2Backend();
      final svc = DuoService(
        backend: backend,
        cacheFile: File(p.join(tmpDir.path, DuoService.cacheFileName)),
        isCloudAvailable: () => true,
      );

      final me = DuoMemberProfile.build(
        userKey: myKey,
        nickname: 'Alex',
        stayMode: 'H',
        shareRooms: false,
        rawSlots: const [],
      );
      final partner = DuoMemberProfile.build(
        userKey: partnerKey,
        nickname: 'Sam',
        stayMode: 'H',
        shareRooms: false,
        rawSlots: const [],
      );
      final seed = DuoLinkState(
        userKey: myKey,
        duoId: 'duo_12345678',
        partnerKey: partnerKey,
        myProfile: me,
        partnerProfile: partner,
      );
      await svc.applyRemoteDocSnapshot(
        myKey,
        DuoRemoteDoc(
          duoId: seed.duoId!,
          memberKeys: [myKey, partnerKey],
          members: {myKey: me, partnerKey: partner},
        ),
      );

      await svc.sendPing(myKey, DuoPingType.chai, nowOverride: baseNow);
      expect(backend.pingWrites, 1);

      // 10s later -> rejected by 30s cooldown.
      await expectLater(
        () => svc.sendPing(
          myKey,
          DuoPingType.bunk,
          nowOverride: baseNow.add(const Duration(seconds: 10)),
        ),
        throwsA(isA<DuoException>()),
      );
      expect(backend.pingWrites, 1);

      // 30s later -> allowed.
      await svc.sendPing(
        myKey,
        DuoPingType.library,
        nowOverride: baseNow.add(const Duration(seconds: 30)),
      );
      expect(backend.pingWrites, 2);
      expect(backend.lastPing?.type, DuoPingType.library);
    });

    test('computes Focus Timer countdown locally across running/pause/resume', () {
      final started = DuoFocusSession.start(
        durationSec: 1500,
        updatedBy: myKey,
        now: baseNow,
      );
      expect(started.liveRemainingSec(baseNow.add(const Duration(seconds: 125))), 1375);
      expect(DuoFocusSession.formatCountdown(1375), '22:55');
      expect(started.focusEndAt(baseNow.add(const Duration(seconds: 125))), isNotNull);

      final paused = started.pause(baseNow.add(const Duration(seconds: 300)), myKey);
      expect(paused.state, DuoFocusState.paused);
      expect(paused.remainingSec, 1200);
      expect(paused.liveRemainingSec(baseNow.add(const Duration(seconds: 900))), 1200);

      final resumed = paused.resume(baseNow.add(const Duration(seconds: 900)), myKey);
      expect(resumed.state, DuoFocusState.running);
      expect(resumed.liveRemainingSec(baseNow.add(const Duration(seconds: 960))), 1140);
    });

    test('WidgetSnapshotBuilder serializes duo payload & parses unify://duo', () {
      expect(WidgetDeepLink.parse('unify://duo'), WidgetDeepLinkTarget.duo);
      expect(WidgetDeepLink.routeFor(WidgetDeepLinkTarget.duo), '/duo');

      final partner = DuoMemberProfile.build(
        userKey: partnerKey,
        nickname: 'Sam',
        stayMode: 'H',
        shareRooms: true,
        rawSlots: const [
          DuoSlot(
            weekday: 6, // Saturday (2027-01-02)
            startMin: 600,
            endMin: 660,
            label: 'Algorithms',
            isLab: false,
            room: 'C1-208',
          ),
        ],
      );
      final map = WidgetSnapshotBuilder.buildMap(
        snapshot: AcademicSnapshot(
          portalId: 'cuims_mohali',
          fetchedAt: baseNow,
          profile: const StudentProfile(uid: '25BCS00001', name: 'Alex'),
        ),
        prefs: const AppPreferences(),
        duoState: DuoLinkState(
          userKey: myKey,
          duoId: 'duo_12345678',
          partnerKey: partnerKey,
          partnerProfile: partner,
          latestPing: DuoPing(
            id: 'p1',
            type: DuoPingType.chai,
            fromKey: partnerKey,
            sentAt: baseNow.subtract(const Duration(minutes: 2)),
          ),
          focusSession: DuoFocusSession.start(
            durationSec: 1500,
            updatedBy: myKey,
            now: baseNow,
          ),
        ),
        now: baseNow,
      );
      final duoMap = map['duo'] as Map<String, dynamic>;
      expect(duoMap['isPaired'], isTrue);
      expect(duoMap['partnerName'], 'Sam');
      expect(duoMap['pingText'], '☕ Chai / Coffee?');
      expect(duoMap['focusEndAt'], isNotNull);
    });
  });

  group('DuoPage v2 UI', () {
    Widget buildDuoHarness({
      required DuoMemberProfile partner,
      DuoPing? ping,
      DuoFocusSession? focus,
      GlobalKey<NavigatorState>? rootNavKey,
    }) {
      final me = DuoMemberProfile.build(
        userKey: myKey,
        nickname: 'Alex',
        stayMode: 'H',
        shareRooms: false,
        rawSlots: const [],
      );
      final ctrl = _SeededDuoController(
        AppState(
          isInitialized: true,
          savedUid: '25BCS00001',
          snapshot: AcademicSnapshot(
            portalId: 'cuims_mohali',
            fetchedAt: baseNow,
            profile: const StudentProfile(uid: '25BCS00001', name: 'Alex'),
          ),
          duoState: DuoLinkState(
            userKey: myKey,
            duoId: 'duo_12345678',
            partnerKey: partnerKey,
            myProfile: me,
            partnerProfile: partner,
            latestPing: ping,
            focusSession: focus,
          ),
        ),
      );
      return ProviderScope(
        overrides: [appControllerProvider.overrideWith((_) => ctrl)],
        child: MaterialApp(
          navigatorKey: rootNavKey,
          theme: CuTheme.dark(),
          home: MediaQuery(
            data: const MediaQueryData(size: Size(360, 800), disableAnimations: true),
            child: DuoPage(nowOverride: baseNow),
          ),
        ),
      );
    }

    testWidgets('shows locked cards when partner toggles off, opens Ping & Focus sheets on root nav',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final rootNavKey = GlobalKey<NavigatorState>();
      final partner = DuoMemberProfile.build(
        userKey: partnerKey,
        nickname: 'Sam',
        stayMode: 'H',
        shareRooms: false,
        rawSlots: const [],
      );

      await tester.pumpWidget(buildDuoHarness(partner: partner, rootNavKey: rootNavKey));
      await tester.pump();

      expect(find.text('Ping'), findsOneWidget);
      expect(find.text('Study Timer'), findsOneWidget);
      expect(find.text('Schedule'), findsOneWidget);
      expect(find.text('Attendance'), findsOneWidget);
      expect(find.text('Academics'), findsOneWidget);
      // Zero idle banner clutter.
      expect(find.textContaining('Focus ·'), findsNothing);
      expect(find.textContaining('Chai / Coffee?'), findsNothing);

      // Attendance locked state.
      await tester.tap(find.text('Attendance'));
      await tester.pump();
      expect(find.text("Attendance isn't shared by Sam"), findsOneWidget);

      // Academics locked state.
      await tester.tap(find.text('Academics'));
      await tester.pump();
      expect(find.text("Academics aren't shared by Sam"), findsOneWidget);

      // Open CampusPingSheet on root navigator.
      await tester.tap(find.byKey(const ValueKey('duo-ping-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(CampusPingSheet), findsOneWidget);
      expect(
        Navigator.of(tester.element(find.byType(CampusPingSheet))),
        same(rootNavKey.currentState),
      );
      Navigator.of(tester.element(find.byType(CampusPingSheet))).pop();
      await tester.pumpAndSettle();

      // Open DuoFocusSheet on root navigator.
      await tester.tap(find.byKey(const ValueKey('duo-focus-btn')));
      await tester.pumpAndSettle();
      expect(find.byType(DuoFocusSheet), findsOneWidget);
      expect(
        Navigator.of(tester.element(find.byType(DuoFocusSheet))),
        same(rootNavKey.currentState),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('renders active focus banner, incoming ping, and shared Attendance/Academics cleanly at 360dp',
        (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final partner = DuoMemberProfile.build(
        userKey: partnerKey,
        nickname: 'Sam',
        stayMode: 'H',
        shareRooms: false,
        rawSlots: const [],
        sharing: const DuoSharingPrefs(
          schedule: true,
          attendance: true,
          marks: true,
          datesheet: true,
        ),
        attendanceSummary: const DuoAttendanceSummary(
          overallPct: 82.4,
          atRiskCount: 1,
          subjects: [
            DuoSharedSubjectAttendance(
              code: '25CSH-201',
              name: 'DBMS',
              pct: 74.2,
              attended: 23,
              delivered: 31,
            ),
          ],
        ),
        marksSummary: const DuoMarksSummary(
          cgpa: 8.42,
          latestSgpa: 8.65,
          latestSem: 'Sem 3',
          subjects: [
            DuoSharedSubjectMark(code: '25CSH-201', name: 'DBMS', internal: '34/40', grade: 'A'),
          ],
        ),
        datesheetSummary: const DuoDatesheetSummary(
          upcoming: [
            DuoSharedExam(code: '25CSH-201', name: 'DBMS', date: '2027-01-10', slot: 'Morning'),
          ],
        ),
      );

      await tester.pumpWidget(
        buildDuoHarness(
          partner: partner,
          ping: DuoPing(
            id: 'p1',
            type: DuoPingType.chai,
            fromKey: partnerKey,
            sentAt: baseNow.subtract(const Duration(minutes: 2)),
          ),
          focus: DuoFocusSession.start(
            durationSec: 1500,
            updatedBy: myKey,
            now: baseNow.subtract(const Duration(seconds: 200)),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('Focus · 21:40 left'), findsOneWidget);
      expect(find.textContaining('☕ Chai / Coffee? · 2m ago'), findsOneWidget);

      await tester.tap(find.text('Attendance'));
      await tester.pump();
      expect(find.text('82.4%'), findsOneWidget);
      expect(find.text('1 < 75%'), findsOneWidget);
      expect(find.text('DBMS'), findsOneWidget);

      await tester.tap(find.text('Academics'));
      await tester.pump();
      expect(find.text('8.42'), findsOneWidget);
      expect(find.text('Sem 3 · SGPA 8.65'), findsOneWidget);
      expect(find.text('Int: 34/40'), findsOneWidget);
      expect(find.text('In 8d'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
