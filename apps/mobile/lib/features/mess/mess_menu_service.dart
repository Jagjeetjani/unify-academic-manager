import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'mess_menu_models.dart';

/// Public anonymous raw GitHub feed for Unify's weekly mess menu JSON.
/// Updated via `tools/mess_menu_admin/` (no GitHub token required on mobile).
const String kMessMenuRemoteUrl =
    'https://raw.githubusercontent.com/Jagjeetjani/unify-mess-menu/main/mess_menu.json';

const Duration kMessMenuCacheTtl = Duration(hours: 6);
const Duration kMessMenuRequestTimeout = Duration(seconds: 8);

class MessMenuLoadResult {
  const MessMenuLoadResult({
    required this.menu,
    required this.source,
    this.rawJson,
    this.fetchedAtIso,
  });

  final WeeklyMessMenu menu;
  /// One of `'cache'`, `'remote'`, or `'bundled'`.
  final String source;
  /// Set when loaded from `'remote'` so callers can persist into `AppPreferences`.
  final Map<String, dynamic>? rawJson;
  /// ISO-8601 fetch timestamp set when loaded from `'remote'`.
  final String? fetchedAtIso;
}

typedef MessMenuHttpGetter = Future<String> Function(Uri uri, Duration timeout);
typedef MessMenuAssetLoader = Future<String> Function(String assetPath);

/// Offline-first weekly mess menu loader with 6-hour cache TTL, anonymous HTTPS
/// fetch with 8s timeout, and graceful fallback (`cache -> bundled asset`).
class MessMenuService {
  const MessMenuService({
    this.remoteUrl = kMessMenuRemoteUrl,
    this.ttl = kMessMenuCacheTtl,
    this.timeout = kMessMenuRequestTimeout,
    MessMenuHttpGetter? httpGet,
    MessMenuAssetLoader? assetLoader,
  })  : _httpGet = httpGet,
        _assetLoader = assetLoader;

  final String remoteUrl;
  final Duration ttl;
  final Duration timeout;
  final MessMenuHttpGetter? _httpGet;
  final MessMenuAssetLoader? _assetLoader;

  static const String bundledAssetPath = 'assets/mess_menu.json';

  static WeeklyMessMenu? tryParseCached(Map<String, dynamic>? rawJson) {
    if (rawJson == null || rawJson.isEmpty) return null;
    try {
      final parsed = WeeklyMessMenu.fromJson(rawJson);
      return parsed.isValid ? parsed : null;
    } catch (_) {
      return null;
    }
  }

  static Future<String> _defaultHttpGet(Uri uri, Duration timeout) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final res = await req.close().timeout(timeout);
      if (res.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${res.statusCode}', uri: uri);
      }
      return await res.transform(utf8.decoder).join().timeout(timeout);
    } finally {
      client.close(force: true);
    }
  }

  Future<WeeklyMessMenu?> _loadBundled() async {
    try {
      final loader = _assetLoader ?? rootBundle.loadString;
      final raw = await loader(bundledAssetPath);
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final normalized = Map<String, dynamic>.from(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
        final parsed = WeeklyMessMenu.fromJson(normalized);
        if (parsed.isValid) return parsed;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// Resolves the best available [WeeklyMessMenu]:
  /// 1. Cached JSON if valid, fresh (`< 6h`), and `!forceRefresh`.
  /// 2. Remote HTTPS JSON (8s timeout) if [remoteUrl] starts with `https://`.
  /// 3. Cached JSON even if stale.
  /// 4. Bundled `assets/mess_menu.json`.
  Future<MessMenuLoadResult?> loadMenu({
    Map<String, dynamic>? cachedJson,
    String cachedFetchedAtIso = '',
    bool forceRefresh = false,
    DateTime? now,
  }) async {
    final refNow = now ?? DateTime.now();
    final cachedMenu = tryParseCached(cachedJson);
    if (cachedMenu != null &&
        !forceRefresh &&
        isMessMenuCacheFresh(cachedFetchedAtIso, now: refNow, ttl: ttl)) {
      return MessMenuLoadResult(menu: cachedMenu, source: 'cache');
    }

    final url = remoteUrl.trim();
    if (url.startsWith('https://')) {
      final baseUri = Uri.tryParse(url);
      if (baseUri != null &&
          baseUri.scheme == 'https' &&
          baseUri.host.isNotEmpty) {
        final uri = forceRefresh
            ? baseUri.replace(queryParameters: {
                ...baseUri.queryParameters,
                't': '${refNow.millisecondsSinceEpoch}',
              })
            : baseUri;
        try {
          final getter = _httpGet ?? _defaultHttpGet;
          final body = await getter(uri, timeout);
          final decoded = jsonDecode(body);
          if (decoded is Map) {
            final normalized = Map<String, dynamic>.from(
              decoded.map((k, v) => MapEntry(k.toString(), v)),
            );
            final parsed = WeeklyMessMenu.fromJson(normalized);
            if (parsed.isValid) {
              return MessMenuLoadResult(
                menu: parsed,
                source: 'remote',
                rawJson: normalized,
                fetchedAtIso: refNow.toIso8601String(),
              );
            }
          }
        } catch (_) {
          // Graceful fallback to cache or bundled asset.
        }
      }
    }

    if (cachedMenu != null) {
      return MessMenuLoadResult(menu: cachedMenu, source: 'cache');
    }
    final bundled = await _loadBundled();
    if (bundled != null) {
      return MessMenuLoadResult(menu: bundled, source: 'bundled');
    }
    return null;
  }
}
