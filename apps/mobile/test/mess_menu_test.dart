import 'dart:convert';
import 'dart:io';
import 'package:cu_pulse/features/mess/mess_menu_models.dart';
import 'package:cu_pulse/features/mess/mess_menu_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_db/local_db.dart';

void main() {
  group('MealMenuItem & WeeklyMessMenu parsing', () {
    test('parses bundled assets/mess_menu.json with unified and split meals', () {
      final file = File('assets/mess_menu.json');
      expect(file.existsSync(), isTrue);
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      final menu = WeeklyMessMenu.fromJson(raw);

      expect(menu.isValid, isTrue);
      expect(menu.version, 1);
      expect(menu.weekOf, isNotEmpty);
      expect(menu.days.length, 7);

      final mon = menu.dayForKey('monday')!;
      expect(mon.breakfast.isSplit, isFalse);
      expect(mon.breakfast.singleLineSummary, contains('Aloo Paratha'));
      expect(mon.snacks.isSplit, isTrue);
      expect(mon.snacks.boys, contains('Samosa'));
      expect(mon.snacks.girls, contains('Bread Pakora'));
      expect(
        mon.snacks.singleLineSummary,
        'Boys: ${mon.snacks.boys} · Girls: ${mon.snacks.girls}',
      );

      final tue = menu.dayForKey('tuesday')!;
      expect(tue.snacks.isSplit, isFalse);

      final sat = menu.dayForKey('saturday')!;
      expect(sat.dinner.isSplit, isTrue);
    });

    test('collapses identical or single-sided maps into unified', () {
      final same = MealMenuItem.fromJson({'boys': 'Tea', 'girls': ' tea '});
      expect(same.isSplit, isFalse);
      expect(same.unified, 'Tea');
      expect(same.singleLineSummary, 'Tea');

      final onlyBoys = MealMenuItem.fromJson({'boys': 'Samosa', 'girls': '  '});
      expect(onlyBoys.isSplit, isFalse);
      expect(onlyBoys.unified, 'Samosa');

      final onlyGirls = MealMenuItem.fromJson({'girls': 'Cutlet'});
      expect(onlyGirls.isSplit, isFalse);
      expect(onlyGirls.unified, 'Cutlet');

      final split = MealMenuItem.fromJson({
        'boys': 'Samosa, Tea',
        'girls': 'Bread Pakora, Tea',
      });
      expect(split.isSplit, isTrue);
      expect(split.singleLineSummary, 'Boys: Samosa, Tea · Girls: Bread Pakora, Tea');
    });

    test('supports future menus.default schema extension', () {
      final menu = WeeklyMessMenu.fromJson({
        'version': 2,
        'weekOf': '2027-01-04',
        'menus': {
          'default': {
            'monday': {'breakfast': 'Idli, Sambhar'},
          },
        },
      });
      expect(menu.isValid, isTrue);
      expect(menu.dayForKey('monday')?.breakfast.singleLineSummary, 'Idli, Sambhar');
    });

    test('resolves weekday/meal items and checks 6h cache TTL accurately', () {
      final menu = WeeklyMessMenu.fromJson({
        'weekOf': '2026-12-28',
        'days': {
          'monday': {
            'snacks': {'boys': 'Samosa', 'girls': 'Pakora'},
            'dinner': 'Paneer, Dal',
          },
        },
      });

      final mon = DateTime(2026, 12, 28, 17, 0); // Monday
      final tue = DateTime(2026, 12, 29, 17, 0); // Tuesday

      expect(resolveMealItem(menu, mon, 'snacks')?.isSplit, isTrue);
      expect(resolveMealItem(menu, mon, 'dinner')?.singleLineSummary, 'Paneer, Dal');
      expect(resolveMealItem(menu, mon, 'breakfast'), isNull);
      expect(resolveMealItem(menu, tue, 'snacks'), isNull);

      final now = DateTime(2026, 12, 28, 12, 0);
      expect(
        isMessMenuCacheFresh(
          now.subtract(const Duration(hours: 5, minutes: 59)).toIso8601String(),
          now: now,
        ),
        isTrue,
      );
      expect(
        isMessMenuCacheFresh(
          now.subtract(const Duration(hours: 6)).toIso8601String(),
          now: now,
        ),
        isFalse,
      );
      expect(isMessMenuCacheFresh('', now: now), isFalse);
      expect(isMessMenuCacheFresh('bad-date', now: now), isFalse);
    });
  });

  group('MessMenuService offline-first loader & AppPreferences', () {
    final sampleCached = <String, dynamic>{
      'version': 1,
      'weekOf': '2026-12-21',
      'days': {
        'monday': {'breakfast': 'Cached Poha'},
      },
    };
    final sampleRemote = <String, dynamic>{
      'version': 1,
      'weekOf': '2026-12-28',
      'days': {
        'monday': {'breakfast': 'Remote Paratha'},
      },
    };
    final sampleBundled = <String, dynamic>{
      'version': 1,
      'weekOf': '2026-12-14',
      'days': {
        'monday': {'breakfast': 'Bundled Idli'},
      },
    };

    test('returns fresh cache without calling remote', () async {
      var httpCalls = 0;
      final service = MessMenuService(
        remoteUrl: 'https://example.com/mess_menu.json',
        httpGet: (_, __) async {
          httpCalls++;
          return jsonEncode(sampleRemote);
        },
        assetLoader: (_) async => jsonEncode(sampleBundled),
      );

      final now = DateTime(2026, 12, 28, 12, 0);
      final res = await service.loadMenu(
        cachedJson: sampleCached,
        cachedFetchedAtIso: now.subtract(const Duration(hours: 2)).toIso8601String(),
        now: now,
      );

      expect(res?.source, 'cache');
      expect(res?.menu.weekOf, '2026-12-21');
      expect(httpCalls, 0);
    });

    test('fetches remote on forceRefresh or stale cache and falls back cleanly', () async {
      final now = DateTime(2026, 12, 28, 12, 0);
      final okService = MessMenuService(
        remoteUrl: 'https://example.com/mess_menu.json',
        httpGet: (_, __) async => jsonEncode(sampleRemote),
        assetLoader: (_) async => jsonEncode(sampleBundled),
      );
      final remoteRes = await okService.loadMenu(
        cachedJson: sampleCached,
        cachedFetchedAtIso: now.toIso8601String(),
        forceRefresh: true,
        now: now,
      );
      expect(remoteRes?.source, 'remote');
      expect(remoteRes?.rawJson?['weekOf'], '2026-12-28');
      expect(remoteRes?.fetchedAtIso, now.toIso8601String());

      final failService = MessMenuService(
        remoteUrl: 'https://example.com/mess_menu.json',
        httpGet: (_, __) async => throw const SocketException('offline'),
        assetLoader: (_) async => jsonEncode(sampleBundled),
      );
      final staleRes = await failService.loadMenu(
        cachedJson: sampleCached,
        cachedFetchedAtIso: now.subtract(const Duration(hours: 10)).toIso8601String(),
        now: now,
      );
      expect(staleRes?.source, 'cache');
      expect(staleRes?.menu.weekOf, '2026-12-21');

      final bundledRes = await failService.loadMenu(now: now);
      expect(bundledRes?.source, 'bundled');
      expect(bundledRes?.menu.weekOf, '2026-12-14');
    });

    test('AppPreferences JSON round-trips cachedMessMenuJson and timestamp', () {
      final prefs = AppPreferences(
        cachedMessMenuJson: sampleRemote,
        messMenuFetchedAtIso: '2026-12-28T07:00:00.000',
      );
      final restored = AppPreferences.fromJson(prefs.toJson());
      expect(restored.cachedMessMenuJson?['weekOf'], '2026-12-28');
      expect(restored.messMenuFetchedAtIso, '2026-12-28T07:00:00.000');

      final cleared = restored.copyWith(
        clearCachedMessMenu: true,
        messMenuFetchedAtIso: '',
      );
      expect(cleared.cachedMessMenuJson, isNull);
      expect(cleared.messMenuFetchedAtIso, isEmpty);
    });
  });
}
