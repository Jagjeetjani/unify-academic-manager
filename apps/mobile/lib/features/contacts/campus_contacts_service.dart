import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'campus_contacts_models.dart';

/// Public anonymous raw GitHub feed matching `kMessMenuRemoteUrl`.
const String kCampusContactsRemoteUrl =
    'https://raw.githubusercontent.com/Jagjeetjani/unify-mess-menu/main/campus_contacts.json';

const Duration kCampusContactsCacheTtl = Duration(hours: 6);
const Duration kCampusContactsRequestTimeout = Duration(seconds: 8);

class CampusContactsLoadResult {
  const CampusContactsLoadResult({
    required this.directory,
    required this.source,
    this.rawJson,
    this.fetchedAtIso,
  });

  final CampusContactsDirectory directory;
  /// One of `'cache'`, `'remote'`, or `'bundled'`.
  final String source;
  final Map<String, dynamic>? rawJson;
  final String? fetchedAtIso;
}

typedef ContactsHttpGetter = Future<String> Function(Uri uri, Duration timeout);
typedef ContactsAssetLoader = Future<String> Function(String assetPath);

/// Offline-first Campus Contacts directory loader mirroring `MessMenuService`:
/// `fresh cache -> remote HTTPS (8s) -> stale cache -> bundled assets/campus_contacts.json`.
class CampusContactsService {
  const CampusContactsService({
    this.remoteUrl = kCampusContactsRemoteUrl,
    this.ttl = kCampusContactsCacheTtl,
    this.timeout = kCampusContactsRequestTimeout,
    ContactsHttpGetter? httpGet,
    ContactsAssetLoader? assetLoader,
  })  : _httpGet = httpGet,
        _assetLoader = assetLoader;

  final String remoteUrl;
  final Duration ttl;
  final Duration timeout;
  final ContactsHttpGetter? _httpGet;
  final ContactsAssetLoader? _assetLoader;

  static const String bundledAssetPath = 'assets/campus_contacts.json';

  static CampusContactsDirectory? tryParseCached(
    Map<String, dynamic>? rawJson,
  ) {
    if (rawJson == null || rawJson.isEmpty) return null;
    try {
      final parsed = CampusContactsDirectory.fromJson(rawJson);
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

  Future<CampusContactsDirectory?> _loadBundled() async {
    try {
      final loader = _assetLoader ?? rootBundle.loadString;
      final raw = await loader(bundledAssetPath);
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final normalized = Map<String, dynamic>.from(
          decoded.map((k, v) => MapEntry(k.toString(), v)),
        );
        final parsed = CampusContactsDirectory.fromJson(normalized);
        if (parsed.isValid) return parsed;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<CampusContactsLoadResult?> loadContacts({
    Map<String, dynamic>? cachedJson,
    String cachedFetchedAtIso = '',
    bool forceRefresh = false,
    DateTime? now,
  }) async {
    final refNow = now ?? DateTime.now();
    final cachedDir = tryParseCached(cachedJson);
    if (cachedDir != null &&
        !forceRefresh &&
        isContactsCacheFresh(cachedFetchedAtIso, now: refNow, ttl: ttl)) {
      return CampusContactsLoadResult(directory: cachedDir, source: 'cache');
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
            final parsed = CampusContactsDirectory.fromJson(normalized);
            if (parsed.isValid) {
              return CampusContactsLoadResult(
                directory: parsed,
                source: 'remote',
                rawJson: normalized,
                fetchedAtIso: refNow.toIso8601String(),
              );
            }
          }
        } catch (_) {
          // Graceful fallback to cache or bundled JSON.
        }
      }
    }

    if (cachedDir != null) {
      return CampusContactsLoadResult(directory: cachedDir, source: 'cache');
    }
    final bundled = await _loadBundled();
    if (bundled != null) {
      return CampusContactsLoadResult(directory: bundled, source: 'bundled');
    }
    return null;
  }
}
