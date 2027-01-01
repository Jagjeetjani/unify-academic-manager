import 'dart:io';
import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/services/academic_calendar_engine.dart';
import 'package:cu_pulse/core/services/duo_engine.dart';
import 'package:cu_pulse/core/services/duo_service.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/dashboard/dashboard_page.dart';
import 'package:cu_pulse/features/duo/duo_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:portal_engine/portal_engine.dart';

class _FakeDuoBackend implements DuoRemoteBackend {
  final Map<String, ({String creatorKey, DateTime expiresAt, DuoMemberProfile profile})>
      codes = {};
  final Map<String, DuoRemoteLink> links = {};
  final Map<String, DuoRemoteDoc> duos = {};

  int getLinkCalls = 0;
  int getDuoCalls = 0;
  int updateCalls = 0;
  int unlinkCalls = 0;

  @override
  Future<DuoRemoteLink?> getLink(String userKey) async {
    getLinkCalls++;
    return links[userKey];
  }

  @override
  Future<DuoRemoteDoc?> getDuo(String duoId) async {
    getDuoCalls++;
    return duos[duoId];
  }

  @override
  Future<void> updateMemberInDuo(
    String duoId,
    String userKey,
    DuoMemberProfile profile,
  ) async {
    updateCalls++;
    final cur = duos[duoId]!;
    final nextMembers = Map<String, DuoMemberProfile>.from(cur.members)
      ..[userKey] = profile;
    duos[duoId] = DuoRemoteDoc(
      duoId: duoId,
      memberKeys: cur.memberKeys,
      members: nextMembers,
    );
  }

  @override
  Future<void> updateLatestPing(String duoId, DuoPing ping) async {}

  @override
  Future<void> updateFocusSession(String duoId, DuoFocusSession session) async {}

  @override
  Stream<DuoRemoteDoc?>? watchDuo(String duoId) => null;

  @override
  Future<DuoPairingCode> createPairCode(
    String userKey,
    DuoMemberProfile profile,
  ) async {
    if (links.containsKey(userKey)) {
      throw const DuoException('Already paired.');
    }
    const code = '123456';
    final exp = DateTime.now().add(const Duration(minutes: 10));
    codes[code] = (creatorKey: userKey, expiresAt: exp, profile: profile);
    return DuoPairingCode(code: code, expiresAt: exp);
  }

  @override
  Future<DuoRemoteDoc> redeemPairCode(
    String code,
    String myKey,
    DuoMemberProfile myProfile,
  ) async {
    final entry = codes[code];
    if (entry == null) throw const DuoException('Code not found.');
    if (!entry.expiresAt.isAfter(DateTime.now())) {
      throw const DuoException('Code expired.');
    }
    if (entry.creatorKey == myKey) {
      throw const DuoException('Cannot pair with self.');
    }
    if (links.containsKey(entry.creatorKey) || links.containsKey(myKey)) {
      throw const DuoException('Already paired.');
    }
    final duoId = 'duo_test_${duos.length + 1}';
    final doc = DuoRemoteDoc(
      duoId: duoId,
      memberKeys: [entry.creatorKey, myKey],
      members: {
        entry.creatorKey: entry.profile,
        myKey: myProfile,
      },
    );
    duos[duoId] = doc;
    links[entry.creatorKey] = DuoRemoteLink(duoId: duoId, partnerKey: myKey);
    links[myKey] = DuoRemoteLink(duoId: duoId, partnerKey: entry.creatorKey);
    codes.remove(code);
    return doc;
  }

  @override
  Future<void> unlinkDuo(String myKey) async {
    unlinkCalls++;
    final link = links.remove(myKey);
    if (link == null) return;
    links.remove(link.partnerKey);
    duos.remove(link.duoId);
  }
}

class _TestDuoAppController extends AppController {
  _TestDuoAppController(AppState initial) {
    state = initial;
  }

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  void runPostBootTasks() {}

  @override
  Future<void> refreshRemoteConfig({bool force = false}) async {}

  @override
  Future<void> refreshMessMenu({bool forceRefresh = false}) async {}

  @override
  Future<void> refreshCampusContacts({bool forceRefresh = false}) async {}

  @override
  Future<void> syncDuo({
    bool force = false,
    List<TimetableSlot>? timetableOverride,
  }) async {}
}

AcademicCalendar _loadEven2027() {
  final raw = File('assets/academic_calendar.json').readAsStringSync();
  return AcademicCalendar.tryParse(raw)!;
}

AcademicSnapshot _makeSnapshot() => AcademicSnapshot(
      portalId: 'cuims_mohali',
      fetchedAt: DateTime(2027, 1, 8, 9),
      profile: const StudentProfile(
        uid: '22BCS99999',
        name: 'Alex Doe',
        program: 'B.E. CSE',
        semester: '4',
      ),
      attendance: const [
        SubjectAttendance(
          subjectCode: 'CS101',
          subjectName: 'Algorithms',
          type: 'LEC',
          delivered: 10,
          attended: 9, // skipping 1 -> 9/11 = 81.8% (safe)
        ),
        SubjectAttendance(
          subjectCode: 'CS102',
          subjectName: 'Networks',
          type: 'LEC',
          delivered: 10,
          attended: 7, // skipping 1 -> 7/11 = 63.6% (unsafe)
        ),
      ],
      timetable: const [
        TimetableSlot(
          dayOfWeek: 'Mon',
          startTime: '09:30',
          endTime: '10:30',
          subjectCode: 'CS101',
          subjectName: 'Algorithms',
          room: 'C3-204',
          sessionType: 'LEC',
        ),
      ],
    );

void main() {
  late AcademicCalendar even2027;

  setUpAll(() {
    even2027 = _loadEven2027();
  });

  group('computeUserKey & privacy hashing', () {
    test('normalizes UID, returns 64-char lowercase hex, never leaks raw UID', () {
      final a = computeUserKey('  22bcs12345  ');
      final b = computeUserKey('22BCS12345');
      expect(a, equals(b));
      expect(a, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(a.toLowerCase().contains('22bcs12345'), isFalse);
      expect(a, isNot(equals(computeUserKey('22BCS12346'))));
    });

    test('strips rooms when shareRooms is false and keeps slotsHash stable', () {
      final withRoom = [
        const DuoSlot(weekday: 1, startMin: 570, endMin: 630, room: 'C3-204', label: 'Algo', isLab: false),
      ];
      final diffRoom = [
        const DuoSlot(weekday: 1, startMin: 570, endMin: 630, room: 'B1-101', label: 'Algo', isLab: false),
      ];

      final h1 = DuoMemberProfile.computeSlotsHash(withRoom, false);
      final h2 = DuoMemberProfile.computeSlotsHash(diffRoom, false);
      expect(h1, equals(h2));

      final profileHidden = DuoMemberProfile.build(
        userKey: computeUserKey('U1'),
        nickname: 'Sam',
        stayMode: 'H',
        shareRooms: false,
        rawSlots: withRoom,
      );
      expect(profileHidden.slots.single.room, isNull);

      final hShared = DuoMemberProfile.computeSlotsHash(withRoom, true);
      expect(hShared, isNot(equals(h1)));
    });
  });

  group('DuoEngine status, calendar, breaks, cutoff & bunk finder', () {
    final partnerSlots = [
      const DuoSlot(weekday: 1, startMin: 570, endMin: 630, room: 'C3-204', label: 'DBMS', isLab: false),
      const DuoSlot(weekday: 1, startMin: 720, endMin: 780, room: 'C3-205', label: 'OS', isLab: false),
    ];

    test('resolves in-class (room vs hidden), free-now, done, holiday, and working Saturday', () {
      final sharedPartner = DuoMemberProfile.build(
        userKey: computeUserKey('P1'),
        nickname: 'Sam',
        stayMode: 'H',
        shareRooms: true,
        rawSlots: partnerSlots,
      );
      final privatePartner = DuoMemberProfile.build(
        userKey: computeUserKey('P1'),
        nickname: 'Sam',
        stayMode: 'H',
        shareRooms: false,
        rawSlots: partnerSlots,
      );

      // Monday 09:46 -> in class
      final inClass = DuoEngine.resolvePartnerStatus(
        DateTime(2027, 1, 4, 9, 46),
        sharedPartner,
        academicCalendar: even2027,
      );
      expect(inClass.kind, PartnerPresenceKind.inClass);
      expect(inClass.headline, 'In C3-204 · Free in 44m');

      final hiddenRoom = DuoEngine.resolvePartnerStatus(
        DateTime(2027, 1, 4, 9, 46),
        privatePartner,
        academicCalendar: even2027,
      );
      expect(hiddenRoom.headline, 'In class · Free in 44m');

      // Monday 10:45 -> free before 12:00 PM
      final free = DuoEngine.resolvePartnerStatus(
        DateTime(2027, 1, 4, 10, 45),
        sharedPartner,
        academicCalendar: even2027,
      );
      expect(free.kind, PartnerPresenceKind.freeNow);
      expect(free.headline, 'Free now · Next at 12:00 PM');

      // Monday 15:00 -> done
      final done = DuoEngine.resolvePartnerStatus(
        DateTime(2027, 1, 4, 15, 0),
        sharedPartner,
        academicCalendar: even2027,
      );
      expect(done.kind, PartnerPresenceKind.doneForToday);
      expect(done.headline, 'Done for today');

      // Campus Holiday (Republic Day 2027-01-26)
      final hol = DuoEngine.resolvePartnerStatus(
        DateTime(2027, 1, 26, 10, 0),
        sharedPartner,
        academicCalendar: even2027,
      );
      expect(hol.kind, PartnerPresenceKind.holiday);
      expect(hol.headline, 'Campus Holiday · Republic Day');
      expect(hol.isFree, isTrue);

      // Working Saturday (2027-01-09 follows Monday!)
      final ws = DuoEngine.resolvePartnerStatus(
        DateTime(2027, 1, 9, 9, 46),
        sharedPartner,
        academicCalendar: even2027,
      );
      expect(ws.kind, PartnerPresenceKind.inClass);
      expect(ws.headline, 'In C3-204 · Free in 44m');
      expect(ws.workingSaturdayNote, 'Working Saturday · Follows Monday');
    });

    test('computes overlapping free windows and holiday free all day', () {
      final mySlots = [
        const DuoSlot(weekday: 1, startMin: 540, endMin: 600, label: 'Algo', isLab: false),
        const DuoSlot(weekday: 1, startMin: 690, endMin: 750, label: 'Lab', isLab: true),
      ];
      final res = DuoEngine.computeCommonBreaks(
        DateTime(2027, 1, 4, 10, 40),
        mySlots,
        partnerSlots,
        academicCalendar: even2027,
      );
      // Busy union: [540,630], [690,780] => Free: [630,690] (60m), [780,1050] (270m)
      expect(res.windows, hasLength(2));
      expect(res.windows.first.startMin, 630);
      expect(res.windows.first.endMin, 690);
      expect(res.nextMeetup!.isActiveNow, isTrue);
      expect(res.nextMeetup!.minutesRemaining, 50);

      final holBreaks = DuoEngine.computeCommonBreaks(
        DateTime(2027, 1, 26, 11, 0),
        mySlots,
        partnerSlots,
        academicCalendar: even2027,
      );
      expect(holBreaks.isHoliday, isTrue);
      expect(holBreaks.holidayTitle, 'Republic Day');
    });

    test('keeps backward-compatible silent defaults stayMode=H and cutoffMin=null', () {
      final profile = DuoMemberProfile.build(
        userKey: computeUserKey('U_COMPAT'),
        nickname: 'Alex',
        stayMode: 'H',
        shareRooms: false,
        rawSlots: const [],
        cutoffMin: null,
      );
      final map = profile.toFirestoreMap(updatedAtValue: 'ts');
      expect(map['stayMode'], 'H');
      expect(map['cutoffMin'], isNull);
      expect(map['shareRooms'], isFalse);
      expect(map['slots'], isEmpty);
    });

    test('findBestBunkTogether excludes labs by default and flags 75% safety', () {
      final snap = _makeSnapshot();
      final mySlots = [
        // 10:30–12:00 Lab (Networks: 7/11 = 63.6%, unsafe, 90m gain)
        const DuoSlot(weekday: 1, startMin: 630, endMin: 720, label: 'Networks', isLab: true),
        // 12:00–12:30 Lecture (Algorithms: 9/11 = 81.8%, safe, 30m gain)
        const DuoSlot(weekday: 1, startMin: 720, endMin: 750, label: 'Algorithms', isLab: false),
      ];
      final partner = [
        const DuoSlot(weekday: 1, startMin: 540, endMin: 630, label: 'DBMS', isLab: false),
        const DuoSlot(weekday: 1, startMin: 750, endMin: 1050, label: 'OS', isLab: false),
      ];

      final noLabs = DuoEngine.findBestBunkTogether(
        targetWeekday: 1,
        mySlots: mySlots,
        partnerSlots: partner,
        myAttendance: snap.attendance,
        includeLabs: false,
        targetPercent: 75.0,
      );
      expect(noLabs, isNotNull);
      expect(noLabs!.slot.label, 'Algorithms');
      expect(noLabs.isAttendanceSafe, isTrue);
      expect(noLabs.projectedPercent!, closeTo(81.8, 0.2));

      final withLabs = DuoEngine.findBestBunkTogether(
        targetWeekday: 1,
        mySlots: mySlots,
        partnerSlots: partner,
        myAttendance: snap.attendance,
        includeLabs: true,
        targetPercent: 75.0,
      );
      expect(withLabs, isNotNull);
      expect(withLabs!.slot.isLab, isTrue);
      expect(withLabs.isAttendanceSafe, isFalse); // Networks 7/11 = 63.6%
    });
  });

  group('DuoService 1-to-1 lock, hash-gated writes & logout isolation', () {
    test('enforces atomic 1-to-1 pairing, hash-gated writes, and logout cache wipe', () async {
      final tmpDir = await Directory.systemTemp.createTemp('duo_test_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));

      final backend = _FakeDuoBackend();
      final cacheFile = File(p.join(tmpDir.path, DuoService.cacheFileName));
      final svc = DuoService(
        backend: backend,
        cacheFile: cacheFile,
        isCloudAvailable: () => true,
      );

      final kA = computeUserKey('USER_A');
      final kB = computeUserKey('USER_B');
      final kC = computeUserKey('USER_C');
      final pA = DuoMemberProfile.build(
        userKey: kA,
        nickname: 'Alex',
        stayMode: 'H',
        shareRooms: false,
        rawSlots: const [
          DuoSlot(weekday: 1, startMin: 570, endMin: 630, label: 'Algo', isLab: false),
        ],
      );
      final pB = DuoMemberProfile.build(
        userKey: kB,
        nickname: 'Sam',
        stayMode: 'D',
        cutoffMin: 1000,
        shareRooms: true,
        rawSlots: const [
          DuoSlot(weekday: 1, startMin: 630, endMin: 690, room: 'B2-104', label: 'DBMS', isLab: false),
        ],
      );

      final gen = await svc.generatePairCode(kA, pA);
      final code = gen.validActiveCode!.code;

      // Cannot pair with self.
      expect(
        () => svc.redeemPairCode(code, kA, pA),
        throwsA(isA<DuoException>()),
      );

      // Pair A <-> B succeeds and deletes code.
      final paired = await svc.redeemPairCode(code, kB, pB);
      expect(paired.isPaired, isTrue);
      expect(backend.codes, isEmpty);

      // Third user cannot hijack an already-used code.
      expect(
        () => svc.redeemPairCode(code, kC, pA),
        throwsA(isA<DuoException>()),
      );

      // Hash-gated sync skips write when nothing changed.
      final updatesBefore = backend.updateCalls;
      await svc.syncDuoState(kB, pB, force: true);
      expect(backend.updateCalls, updatesBefore);

      // Write triggers only when schedule/privacy/profile changes.
      final pBUpdated = DuoMemberProfile.build(
        userKey: kB,
        nickname: 'Sam',
        stayMode: 'D',
        cutoffMin: 1020,
        shareRooms: true,
        rawSlots: pB.slots,
      );
      await svc.syncDuoState(kB, pBUpdated, force: true);
      expect(backend.updateCalls, updatesBefore + 1);

      // Logout clears ONLY local cache without unlinking cloud Duo.
      await svc.clearLocalCacheOnly();
      expect(await cacheFile.exists(), isFalse);
      expect(backend.unlinkCalls, 0);
      expect(backend.links.containsKey(kA), isTrue);
      expect(backend.links.containsKey(kB), isTrue);

      // Another user loading cache sees unpaired state (zero leakage).
      final otherUserCache = await svc.loadCached(kC);
      expect(otherUserCache.isPaired, isFalse);
    });
  });

  group('DuoPage & DashboardPage widget tests', () {
    testWidgets('/duo unpaired renders connected-orb hero, segmented tabs & no curfew/stay UI', (tester) async {
      final snap = _makeSnapshot();
      final ctrl = _TestDuoAppController(
        AppState(
          isInitialized: true,
          snapshot: snap,
          academicCalendar: even2027,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('duo-unpaired'),
          overrides: [appControllerProvider.overrideWith((_) => ctrl)],
          child: MaterialApp(
            theme: CuTheme.amoled(),
            home: const MediaQuery(
              data: MediaQueryData(size: Size(390, 844), disableAnimations: true),
              child: DuoPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Duo Mode'), findsOneWidget);
      expect(find.text('PRIVATE 1-TO-1 SCHEDULE SYNC'), findsOneWidget);
      expect(find.text('Ready to pair'), findsOneWidget);
      expect(find.text('Share Classroom Codes'), findsOneWidget);
      expect(find.text('Hostel'), findsNothing);
      expect(find.text('Day Scholar'), findsNothing);
      expect(find.textContaining('Curfew'), findsNothing);

      // Starts on Generate Code tab.
      expect(find.text('Generate Code'), findsOneWidget);
      expect(find.text('Generate 6-Digit Code'), findsOneWidget);
      expect(find.text('Pair Duo'), findsNothing);

      // Switch to Enter Partner's Code tab.
      await tester.tap(find.text("Enter Partner's Code"));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('duo-otp-input')), findsOneWidget);
      expect(find.text('Pair Duo'), findsOneWidget);

      // Also verify Light Mode renders cleanly without errors.
      final lightCtrl = _TestDuoAppController(
        AppState(
          isInitialized: true,
          snapshot: snap,
          academicCalendar: even2027,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('duo-unpaired-light'),
          overrides: [appControllerProvider.overrideWith((_) => lightCtrl)],
          child: MaterialApp(
            theme: CuTheme.light(),
            home: const MediaQuery(
              data: MediaQueryData(size: Size(360, 800), disableAnimations: true),
              child: DuoPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ready to pair'), findsOneWidget);

      final homeCtrl = _TestDuoAppController(
        AppState(
          isInitialized: true,
          snapshot: snap,
          academicCalendar: even2027,
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('home-unpaired'),
          overrides: [appControllerProvider.overrideWith((_) => homeCtrl)],
          child: MaterialApp(
            theme: CuTheme.amoled(),
            home: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
              child: DashboardPage(nowOverride: DateTime(2027, 1, 4, 10, 0)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-duo-live-card')), findsNothing);
    });

    testWidgets('/duo renders paired dual-ring hero without curfew and Home shows Duo Live Card', (tester) async {
      final snap = _makeSnapshot();
      final kMe = computeUserKey('22BCS99999');
      final kPartner = computeUserKey('PARTNER_1');
      final myProfile = DuoMemberProfile.build(
        userKey: kMe,
        nickname: 'Alex',
        stayMode: 'H',
        cutoffMin: null,
        shareRooms: false,
        rawSlots: const [
          DuoSlot(weekday: 1, startMin: 570, endMin: 630, label: 'Algorithms', isLab: false),
        ],
      );
      final partnerProfile = DuoMemberProfile.build(
        userKey: kPartner,
        nickname: 'Sam',
        stayMode: 'H',
        cutoffMin: null,
        shareRooms: true,
        rawSlots: const [
          DuoSlot(weekday: 1, startMin: 570, endMin: 630, room: 'C3-204', label: 'DBMS', isLab: false),
        ],
      );
      final ctrl = _TestDuoAppController(
        AppState(
          isInitialized: true,
          snapshot: snap,
          academicCalendar: even2027,
          duoState: DuoLinkState(
            userKey: kMe,
            duoId: 'duo_1',
            partnerKey: kPartner,
            myProfile: myProfile,
            partnerProfile: partnerProfile,
            lastSyncedAt: DateTime(2027, 1, 4, 9, 45),
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('duo-paired'),
          overrides: [appControllerProvider.overrideWith((_) => ctrl)],
          child: MaterialApp(
            theme: CuTheme.amoled(),
            home: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
              child: DuoPage(nowOverride: DateTime(2027, 1, 4, 9, 46)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('You'), findsOneWidget);
      expect(find.text('Sam'), findsOneWidget);
      expect(find.text('In C3-204 · Free in 44m'), findsOneWidget);
      expect(find.textContaining('Next Meetup'), findsOneWidget);
      expect(find.text('COMMON BREAKS TODAY'), findsOneWidget);
      expect(find.text('BUNK TOGETHER FINDER'), findsOneWidget);
      expect(find.textContaining('Time left together today'), findsNothing);

      final homeCtrl = _TestDuoAppController(
        AppState(
          isInitialized: true,
          snapshot: snap,
          academicCalendar: even2027,
          duoState: DuoLinkState(
            userKey: kMe,
            duoId: 'duo_1',
            partnerKey: kPartner,
            myProfile: myProfile,
            partnerProfile: partnerProfile,
            lastSyncedAt: DateTime(2027, 1, 4, 9, 45),
          ),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          key: const ValueKey('home-paired'),
          overrides: [appControllerProvider.overrideWith((_) => homeCtrl)],
          child: MaterialApp(
            theme: CuTheme.light(),
            home: MediaQuery(
              data: const MediaQueryData(size: Size(390, 844), disableAnimations: true),
              child: DashboardPage(nowOverride: DateTime(2027, 1, 4, 9, 46)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-duo-live-card')), findsOneWidget);
      expect(find.text('Sam'), findsOneWidget);
      expect(find.text('In C3-204 · Free in 44m'), findsOneWidget);
    });
  });
}
