import 'dart:convert';
import 'dart:io';
import 'package:cu_pulse/app/theme.dart';
import 'package:cu_pulse/core/state/app_controller.dart';
import 'package:cu_pulse/features/contacts/campus_contacts_models.dart';
import 'package:cu_pulse/features/contacts/campus_contacts_page.dart';
import 'package:cu_pulse/features/contacts/campus_contacts_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';
import 'package:portal_engine/portal_engine.dart';

class _ContactsTestController extends AppController {
  _ContactsTestController(AppState initial) {
    state = initial;
  }

  @override
  Future<void> bootstrap({bool deferPostBootTasks = false}) async {}

  @override
  Future<void> refreshCampusContacts({bool forceRefresh = false}) async {}
}

void main() {
  test('bundled campus_contacts.json matches repo config byte-for-byte and validates schema', () {
    final repoFile = File('../../config/campus_contacts.json');
    final assetFile = File('assets/campus_contacts.json');
    expect(repoFile.existsSync(), isTrue);
    expect(assetFile.existsSync(), isTrue);
    expect(assetFile.readAsBytesSync(), repoFile.readAsBytesSync());

    final decoded = jsonDecode(assetFile.readAsStringSync()) as Map<String, dynamic>;
    final dir = CampusContactsDirectory.fromJson(decoded);
    expect(dir.schemaVersion, 1);
    expect(dir.lastVerified, '2026-12');
    expect(formatContactsVerifiedLabel(dir.lastVerified), 'Verified Dec 2026');
    expect(dir.helplineIvr, hasLength(9));
    expect(dir.infoDesks, hasLength(8));
    expect(dir.contacts, hasLength(20));
    expect(dir.emergencyContacts, hasLength(5));
    expect(dir.isValid, isTrue);

    // Keyword search across tags, emails, locations, and categories
    expect(
      filterCampusContacts(contacts: dir.contacts, query: 'ambulance')
          .map((c) => c.id),
      contains('medical_emergency'),
    );
    expect(
      filterCampusContacts(contacts: dir.contacts, query: 'bus').map((c) => c.id),
      contains('transport_services'),
    );
    expect(
      filterCampusContacts(contacts: dir.contacts, query: 'refund')
          .map((c) => c.id),
      contains('accounts_fees'),
    );
    expect(
      filterCampusContacts(contacts: dir.contacts, query: 'culms')
          .map((c) => c.id),
      contains('culms_helpdesk'),
    );
    expect(
      filterCampusContacts(contacts: dir.contacts, query: 'B1').map((c) => c.id),
      containsAll(['registrar_office', 'scholarship_branch']),
    );
  });

  test('CampusContactsService supports remote fetch, cache TTL, and bundled fallback', () async {
    final assetRaw = File('assets/campus_contacts.json').readAsStringSync();
    final now = DateTime(2026, 12, 29, 12, 0);

    // 1. Offline fallback to bundled JSON
    final fallbackSvc = CampusContactsService(
      remoteUrl: 'https://example.invalid/campus_contacts.json',
      httpGet: (_, __) async => throw const SocketException('offline'),
      assetLoader: (_) async => assetRaw,
    );
    final bundledRes = await fallbackSvc.loadContacts(now: now);
    expect(bundledRes, isNotNull);
    expect(bundledRes!.source, 'bundled');
    expect(bundledRes.directory.contacts, hasLength(20));

    // 2. Remote success persists raw JSON and timestamp
    final remoteSvc = CampusContactsService(
      remoteUrl: 'https://example.invalid/campus_contacts.json',
      httpGet: (_, __) async => assetRaw,
      assetLoader: (_) async => assetRaw,
    );
    final remoteRes = await remoteSvc.loadContacts(now: now);
    expect(remoteRes!.source, 'remote');
    expect(remoteRes.rawJson, isNotNull);

    // 3. Fresh cache avoids hitting network
    var hitNetwork = false;
    final cacheSvc = CampusContactsService(
      remoteUrl: 'https://example.invalid/campus_contacts.json',
      httpGet: (_, __) async {
        hitNetwork = true;
        return assetRaw;
      },
      assetLoader: (_) async => assetRaw,
    );
    final cachedRes = await cacheSvc.loadContacts(
      cachedJson: remoteRes.rawJson,
      cachedFetchedAtIso: now.subtract(const Duration(hours: 1)).toIso8601String(),
      now: now,
    );
    expect(cachedRes!.source, 'cache');
    expect(hitNetwork, isFalse);
  });

  test('buildInstitutionalMailtoUri prefills student metadata and falls back cleanly', () {
    final blank = buildInstitutionalMailtoUri(email: 'studentcare@cumail.in');
    expect(blank.scheme, 'mailto');
    expect(blank.path, 'studentcare@cumail.in');
    expect(blank.hasQuery, isFalse);

    final prefilled = buildInstitutionalMailtoUri(
      email: 'ar.result@cumail.in',
      profile: const StudentProfile(
        uid: '23BCS00001',
        name: 'Sample Student',
        program: 'CS201::B.E. (CSE)',
        section: '23BCS_KRG-3B',
      ),
    );
    expect(prefilled.scheme, 'mailto');
    expect(prefilled.path, 'ar.result@cumail.in');
    final decodedQuery = Uri.decodeComponent(prefilled.query);
    expect(decodedQuery, contains('Query — 23BCS00001'));
    expect(decodedQuery, contains('Sample Student'));
    expect(decodedQuery, contains('Program: B.E. (CSE)'));
    expect(decodedQuery, contains('Section: 23BCS_KRG-3B'));
  });

  testWidgets('CampusContactsPage renders SOS pin, search, IVR & Info Desks cleanly at 360dp, 393dp & 1.3x', (tester) async {
    final raw = jsonDecode(File('assets/campus_contacts.json').readAsStringSync())
        as Map<String, dynamic>;
    final dir = CampusContactsDirectory.fromJson(raw);
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    for (final (size, scale) in const [
      (Size(360, 800), 1.0),
      (Size(393, 852), 1.0),
      (Size(360, 800), 1.3),
    ]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey('contacts-${size.width}-$scale'),
          overrides: [
            appControllerProvider.overrideWith(
              (_) => _ContactsTestController(
                AppState(
                  isInitialized: true,
                  bundle: PortalBundle.cuimsDefault(),
                  campusContacts: dir,
                  preferences: const AppPreferences(portalId: 'cuims_mohali'),
                ),
              ),
            ),
          ],
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: MaterialApp(
              theme: CuTheme.dark(),
              home: const CampusContactsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('24×7 EMERGENCY SOS'), findsOneWidget);
      expect(find.text('Medical'), findsOneWidget);
      expect(find.text('Security'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Verified Dec 2026'),
        350,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Verified Dec 2026'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }

    // Scroll back up to search bar and verify keyword filtering
    await tester.scrollUntilVisible(
      find.byType(TextField),
      -350,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(find.byType(TextField), 'culms');
    await tester.pumpAndSettle();
    expect(find.text('CULMS / Blackboard Helpdesk'), findsOneWidget);
    expect(find.text('Transport Services'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
