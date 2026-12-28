import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import '../core/portal_bundle.dart';
import '../core/portal_result.dart';
import 'operation_queue.dart';
import 'pacer.dart';

class PortalRedirectHop {
  const PortalRedirectHop({required this.status, required this.locationPath});
  final int status;
  final String locationPath;

  Map<String, dynamic> toJson() => {
        'status': status,
        'location': locationPath,
      };
}

class PortalSetCookieMeta {
  const PortalSetCookieMeta({
    required this.name,
    required this.empty,
    required this.expired,
  });

  final String name;
  final bool empty;
  final bool expired;

  Map<String, dynamic> toJson() => {
        'name': name,
        'empty': empty,
        'expired': expired,
      };
}

/// Strictly zero-PII HTTP forensic trace metadata (never stores cookie values,
/// query tokens, passwords, or response bodies).
class PortalHttpTrace {
  const PortalHttpTrace({
    required this.requestedPath,
    required this.redirectChain,
    required this.sentCookieNames,
    this.cookieValueLengths = const {},
    required this.receivedSetCookies,
    required this.sentRefererPath,
    required this.sentHeaderNames,
    this.responseHeaders = const {},
    this.menuLinkCount,
    this.remoteIp,
  });

  final String requestedPath;
  final List<PortalRedirectHop> redirectChain;
  final List<String> sentCookieNames;
  /// Integer value lengths per cookie name only — NEVER raw cookie values.
  final Map<String, int> cookieValueLengths;
  final List<PortalSetCookieMeta> receivedSetCookies;
  final String sentRefererPath;
  final List<String> sentHeaderNames;
  /// Safe non-sensitive response headers only (never `set-cookie` values).
  final Map<String, String> responseHeaders;
  final int? menuLinkCount;
  /// Public server A-record IP pinned for this session (never client IP).
  final String? remoteIp;

  Map<String, dynamic> toJson() => {
        'requestedPath': requestedPath,
        'redirectChain': redirectChain.map((h) => h.toJson()).toList(),
        'sentCookieNames': sentCookieNames,
        'cookieValueLengths': cookieValueLengths,
        'receivedSetCookieNames':
            receivedSetCookies.map((c) => c.toJson()).toList(),
        if (sentRefererPath.isNotEmpty) 'sentReferer': sentRefererPath,
        'sentHeaders': sentHeaderNames,
        if (responseHeaders.isNotEmpty) 'responseHeaders': responseHeaders,
        if (menuLinkCount != null) 'menuLinkCount': menuLinkCount,
        if (remoteIp != null && remoteIp!.isNotEmpty) 'remoteIp': remoteIp,
      };
}

class PortalHttpResponse {
  const PortalHttpResponse({
    required this.statusCode,
    required this.body,
    required this.finalUri,
    required this.headers,
    this.trace,
  });

  final int statusCode;
  final String body;
  final Uri finalUri;
  final Map<String, List<String>> headers;
  final PortalHttpTrace? trace;
}

class _StoredCookie {
  const _StoredCookie({
    required this.name,
    required this.value,
    required this.path,
    this.expiresAtUtc,
  });

  final String name;
  final String value;
  final String path;
  final DateTime? expiresAtUtc;

  bool isExpired(DateTime nowUtc) =>
      expiresAtUtc != null && !expiresAtUtc!.isAfter(nowUtc);

  bool matchesPath(String requestPath) {
    final normalizedReq = requestPath.isEmpty ? '/' : requestPath;
    if (path == '/') return true;
    if (normalizedReq == path) return true;
    if (normalizedReq.startsWith(path)) {
      return path.endsWith('/') || normalizedReq[path.length] == '/';
    }
    return false;
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        'value': value,
        'path': path,
        if (expiresAtUtc != null)
          'expiresAtUtc': expiresAtUtc!.toIso8601String(),
      };

  static _StoredCookie? fromJson(Map<String, dynamic> j) {
    final name = j['name'] as String?;
    final value = j['value'] as String?;
    if (name == null || name.isEmpty || value == null || value.isEmpty) {
      return null;
    }
    final expRaw = j['expiresAtUtc'] as String?;
    return _StoredCookie(
      name: name,
      value: value,
      path: (j['path'] as String?)?.isNotEmpty == true
          ? j['path'] as String
          : '/',
      expiresAtUtc: expRaw == null ? null : DateTime.tryParse(expRaw)?.toUtc(),
    );
  }
}

/// RFC-lenient cookie store needed because CUIMS issues cookie names containing `/`
/// (e.g. `UIMSLoginCookie12/27/2026`), which causes `dart:io` Cookie parsing and
/// `dio_cookie_manager` to throw `FormatException`.
/// Supports host/path scoping, expiry pruning, and JSON serialization.
class LenientCookieJar {
  final Map<String, Map<String, _StoredCookie>> _byHost = {};

  static String _defaultPath(String uriPath) {
    if (uriPath.isEmpty || !uriPath.startsWith('/')) return '/';
    final lastSlash = uriPath.lastIndexOf('/');
    if (lastSlash <= 0) return '/';
    return uriPath.substring(0, lastSlash);
  }

  void _pruneExpired(DateTime nowUtc) {
    for (final entry in _byHost.entries.toList()) {
      entry.value.removeWhere((_, c) => c.isExpired(nowUtc));
      if (entry.value.isEmpty) _byHost.remove(entry.key);
    }
  }

  void saveFromHeaders(
    Uri uri,
    List<String>? setCookieHeaders, {
    bool ignoreEmptyDeletes = false,
  }) {
    if (setCookieHeaders == null || setCookieHeaders.isEmpty) return;
    final nowUtc = DateTime.now().toUtc();
    final host = uri.host.toLowerCase();
    final jar = _byHost.putIfAbsent(host, () => {});
    for (final raw in setCookieHeaders) {
      final parts = raw.split(';');
      if (parts.isEmpty) continue;
      final kv = parts.first.trim();
      final eq = kv.indexOf('=');
      if (eq <= 0) continue;
      final name = kv.substring(0, eq).trim();
      final value = kv.substring(eq + 1).trim();

      var path = _defaultPath(uri.path);
      DateTime? expiresAtUtc;
      var deleted = value.isEmpty;

      for (final attr in parts.skip(1)) {
        final trimmed = attr.trim();
        final low = trimmed.toLowerCase();
        if (low.startsWith('max-age=')) {
          final secs = int.tryParse(trimmed.substring(8).trim());
          if (secs != null) {
            if (secs <= 0) {
              deleted = true;
            } else {
              expiresAtUtc = nowUtc.add(Duration(seconds: secs));
            }
          }
        } else if (low.startsWith('expires=')) {
          final expStr = trimmed.substring(8).trim();
          try {
            final parsed = HttpDate.parse(expStr).toUtc();
            expiresAtUtc ??= parsed;
            if (!parsed.isAfter(nowUtc)) deleted = true;
          } catch (_) {
            // Ignore malformed expires attribute; treat as session cookie.
          }
        } else if (low.startsWith('path=')) {
          final p = trimmed.substring(5).trim();
          if (p.startsWith('/')) path = p;
        }
      }

      final key = '$path|$name';
      final isExpired = expiresAtUtc != null && !expiresAtUtc.isAfter(nowUtc);
      if (deleted || isExpired) {
        if (!ignoreEmptyDeletes) {
          jar.remove(key);
        }
      } else {
        jar[key] = _StoredCookie(
          name: name,
          value: value,
          path: path,
          expiresAtUtc: expiresAtUtc,
        );
      }
    }
    if (jar.isEmpty) _byHost.remove(host);
  }

  /// Extracts zero-PII `Set-Cookie` metadata (names + empty/expired flags only).
  static List<PortalSetCookieMeta> inspectSetCookieHeaders(
    List<String>? setCookieHeaders, {
    DateTime? nowUtc,
  }) {
    if (setCookieHeaders == null || setCookieHeaders.isEmpty) return const [];
    final now = (nowUtc ?? DateTime.now()).toUtc();
    final out = <PortalSetCookieMeta>[];
    for (final raw in setCookieHeaders) {
      final parts = raw.split(';');
      if (parts.isEmpty) continue;
      final kv = parts.first.trim();
      final eq = kv.indexOf('=');
      if (eq <= 0) continue;
      final name = kv.substring(0, eq).trim();
      final value = kv.substring(eq + 1).trim();
      var expired = false;
      for (final attr in parts.skip(1)) {
        final trimmed = attr.trim();
        final low = trimmed.toLowerCase();
        if (low.startsWith('max-age=')) {
          final secs = int.tryParse(trimmed.substring(8).trim());
          if (secs != null && secs <= 0) expired = true;
        } else if (low.startsWith('expires=')) {
          try {
            final parsed = HttpDate.parse(trimmed.substring(8).trim()).toUtc();
            if (!parsed.isAfter(now)) expired = true;
          } catch (_) {
            // Ignore malformed date.
          }
        }
      }
      out.add(PortalSetCookieMeta(
        name: name,
        empty: value.isEmpty,
        expired: expired,
      ));
    }
    return out;
  }

  Map<String, String> cookiesFor(Uri uri) {
    final nowUtc = DateTime.now().toUtc();
    _pruneExpired(nowUtc);
    final jar = _byHost[uri.host.toLowerCase()];
    if (jar == null || jar.isEmpty) return const {};
    // Longer path matches take precedence per RFC 6265 ordering.
    final matches = jar.values.where((c) => c.matchesPath(uri.path)).toList()
      ..sort((a, b) => a.path.length.compareTo(b.path.length));
    final out = <String, String>{};
    for (final c in matches) {
      if (c.value.isEmpty) continue;
      out[c.name] = c.value;
    }
    return Map<String, String>.unmodifiable(out);
  }

  /// Returns sorted cookie name -> integer value length ONLY (never values).
  Map<String, int> cookieValueLengthsFor(Uri uri) {
    final cookies = cookiesFor(uri);
    final names = cookies.keys.toList()..sort();
    return {for (final n in names) n: cookies[n]!.length};
  }

  String cookieHeaderFor(Uri uri) {
    final cookies = cookiesFor(uri);
    if (cookies.isEmpty) return '';
    return cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  /// Serializes non-expired cookies with host/path/expiry metadata to JSON.
  String toJsonString({DateTime? nowUtc}) {
    final now = (nowUtc ?? DateTime.now()).toUtc();
    _pruneExpired(now);
    final map = <String, List<Map<String, dynamic>>>{};
    for (final entry in _byHost.entries) {
      final list = entry.value.values.map((c) => c.toJson()).toList();
      if (list.isNotEmpty) map[entry.key] = list;
    }
    return jsonEncode({'v': 1, 'hosts': map});
  }

  /// Hydrates previously serialized cookies, skipping expired or invalid entries.
  void loadFromJsonString(String raw, {DateTime? nowUtc}) {
    if (raw.trim().isEmpty) return;
    final now = (nowUtc ?? DateTime.now()).toUtc();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final hosts = decoded['hosts'];
      if (hosts is! Map<String, dynamic>) return;
      _byHost.clear();
      for (final entry in hosts.entries) {
        final host = entry.key.toLowerCase();
        final list = entry.value;
        if (list is! List<dynamic>) continue;
        final jar = <String, _StoredCookie>{};
        for (final item in list) {
          if (item is! Map<String, dynamic>) continue;
          final cookie = _StoredCookie.fromJson(item);
          if (cookie == null || cookie.isExpired(now)) continue;
          jar['${cookie.path}|${cookie.name}'] = cookie;
        }
        if (jar.isNotEmpty) _byHost[host] = jar;
      }
    } catch (_) {
      // Corrupt persisted cookie payloads are safely ignored.
    }
  }

  void clear() => _byHost.clear();
}

class _LenientCookieInterceptor extends Interceptor {
  _LenientCookieInterceptor(this.jar);
  final LenientCookieJar jar;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final hdr = jar.cookieHeaderFor(options.uri);
    if (hdr.isNotEmpty) {
      options.headers['Cookie'] = hdr;
    }
    handler.next(options);
  }

  @override
  void onResponse(Response<dynamic> response, ResponseInterceptorHandler handler) {
    final isErrPage =
        response.realUri.path.toLowerCase().endsWith('/error.html');
    jar.saveFromHeaders(
      response.realUri,
      response.headers['set-cookie'],
      ignoreEmptyDeletes: isErrPage,
    );
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final res = err.response;
    if (res != null) {
      jar.saveFromHeaders(
        res.realUri,
        res.headers['set-cookie'],
        ignoreEmptyDeletes: true,
      );
    }
    handler.next(err);
  }
}

/// Hardened HTTPS-only Dio transport with lenient cookie jar, optional host
/// allowlist pinning, pacing, and FIFO queue. Never bypasses TLS verification.
class PortalTransport {
  PortalTransport({
    required this.bundle,
    LenientCookieJar? cookieJar,
    Dio? dio,
    Set<String>? allowedHosts,
    AspxPageRateLimiter? pageRateLimiter,
    bool allowInsecureLocalhostForTests = false,
  })  : _cookieJar = cookieJar ?? LenientCookieJar(),
        _allowedHosts = allowedHosts?.map((h) => h.toLowerCase()).toSet(),
        _allowInsecureLocalhostForTests = allowInsecureLocalhostForTests,
        _pacer = Pacer(
          minDelayMs: bundle.pacing.minDelayMs,
          jitterMs: bundle.pacing.jitterMs,
        ),
        _pageLimiter = pageRateLimiter ??
            AspxPageRateLimiter(
              minGapMs: bundle.pacing.pageMinDelayMs,
              jitterMs: bundle.pacing.pageJitterMs,
              windowMs: bundle.pacing.pageMinDelayMs > 0 ? 9500 : 0,
              maxPerWindow: 2,
            ),
        _dio = dio ??
            Dio(
              BaseOptions(
                baseUrl: bundle.baseUrl,
                connectTimeout: Duration(seconds: bundle.pacing.timeoutSeconds),
                receiveTimeout: Duration(seconds: bundle.pacing.timeoutSeconds),
                sendTimeout: Duration(seconds: bundle.pacing.timeoutSeconds),
                followRedirects: false, // Manual redirect tracking preserves lenient cookies on every hop!
                headers: Map<String, dynamic>.from(bundle.headers),
                responseType: ResponseType.plain,
                validateStatus: (status) => status != null && status < 500,
              ),
            ) {
    if (dio == null) {
      _configurePinnedHttpClient(_dio);
    }
    _dio.interceptors.add(_LenientCookieInterceptor(_cookieJar));
  }

  final PortalBundle bundle;
  final LenientCookieJar _cookieJar;
  final Dio _dio;
  final Pacer _pacer;
  final AspxPageRateLimiter _pageLimiter;
  final Set<String>? _allowedHosts;
  final OperationQueue queue = OperationQueue();
  final bool _allowInsecureLocalhostForTests;
  final Map<String, InternetAddress> _pinnedIps = {};
  String? _lastRemoteIp;

  AspxPageRateLimiter get pageLimiter => _pageLimiter;

  /// Returns the currently pinned server A-record IP for [host], if resolved.
  String? pinnedIpFor(String host) => _pinnedIps[host.toLowerCase()]?.address;

  /// Pins DNS resolution to the first resolved A-record per host for the lifetime
  /// of a session so multi-homed IIS portals (e.g. `students.cuchd.in`) never
  /// bounce a session mid-sync between separate nodes. Strictly preserves TLS SNI
  /// and OS certificate verification (zero `badCertificateCallback` bypasses).
  void _configurePinnedHttpClient(Dio dio) {
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient();
        client.connectionTimeout =
            Duration(seconds: bundle.pacing.timeoutSeconds);
        client.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) async {
          if (proxyHost != null && proxyHost.isNotEmpty) {
            return Socket.startConnect(proxyHost, proxyPort ?? 80);
          }
          final hostKey = uri.host.toLowerCase();
          var targetIp = _pinnedIps[hostKey];
          if (targetIp == null) {
            final parsedLiteral = InternetAddress.tryParse(uri.host);
            if (parsedLiteral != null) {
              targetIp = parsedLiteral;
            } else {
              var addrs = await InternetAddress.lookup(
                uri.host,
                type: InternetAddressType.IPv4,
              );
              if (addrs.isEmpty) {
                addrs = await InternetAddress.lookup(uri.host);
              }
              targetIp = addrs.first;
            }
            _pinnedIps[hostKey] = targetIp;
          }
          _lastRemoteIp = targetIp.address;
          final port = uri.hasPort
              ? uri.port
              : (uri.scheme == 'https' ? 443 : 80);
          if (uri.scheme == 'https') {
            Socket? raw;
            var cancelled = false;
            final secured = () async {
              raw = await Socket.connect(
                targetIp!,
                port,
                timeout: Duration(seconds: bundle.pacing.timeoutSeconds),
              );
              if (cancelled) {
                raw?.destroy();
                throw const SocketException('Connection cancelled');
              }
              // Preserves TLS SNI & strict certificate validation for uri.host.
              return SecureSocket.secure(raw!, host: uri.host);
            }();
            return ConnectionTask.fromSocket(secured, () {
              cancelled = true;
              raw?.destroy();
            });
          }
          return Socket.startConnect(targetIp, port);
        };
        return client;
      },
    );
  }

  LenientCookieJar get cookieJar => _cookieJar;
  Set<String>? get allowedHosts =>
      _allowedHosts == null ? null : Set.unmodifiable(_allowedHosts);

  bool _isAllowedUri(Uri uri) {
    final host = uri.host.toLowerCase();
    if (_allowInsecureLocalhostForTests &&
        uri.scheme == 'http' &&
        (host == 'localhost' || host == '127.0.0.1')) {
      return true;
    }
    if (uri.scheme != 'https') return false;
    if (_allowedHosts != null && !_allowedHosts.contains(host)) {
      return false;
    }
    return true;
  }

  Uri _resolve(String pathOrUrl) {
    final parsed = Uri.parse(pathOrUrl);
    if (parsed.hasScheme) return parsed;
    final base = Uri.parse(bundle.baseUrl);
    return base.resolveUri(parsed);
  }

  static const Set<String> _safeResponseHeaderNames = {
    'server',
    'x-powered-by',
    'x-aspnet-version',
    'cache-control',
    'connection',
    'via',
    'cf-ray',
    'alt-svc',
    'content-encoding',
    'x-frame-options',
    'arraffinity',
    'date',
  };

  /// Copies only non-sensitive response header names/values (never `set-cookie`).
  static Map<String, String> pickSafeResponseHeaders(
    Map<String, List<String>> raw,
  ) {
    final out = <String, String>{};
    for (final entry in raw.entries) {
      final low = entry.key.toLowerCase();
      if (_safeResponseHeaderNames.contains(low) && entry.value.isNotEmpty) {
        out[low] = entry.value.join(', ');
      }
    }
    return out;
  }

  /// Formats a URI down to path + safe query keys (masking personal/long query values
  /// while preserving static route-mode `?type=` keys).
  static String scrubUriForTrace(Uri uri) {
    if (uri.queryParameters.isEmpty) return uri.path.isEmpty ? '/' : uri.path;
    final parts = <String>[];
    for (final entry in uri.queryParameters.entries) {
      final k = entry.key;
      final v = entry.value;
      if (k.toLowerCase() == 'type' && v.length <= 48) {
        parts.add('$k=$v');
      } else {
        parts.add('$k=<MASKED>');
      }
    }
    return '${uri.path.isEmpty ? "/" : uri.path}?${parts.join("&")}';
  }

  static String _scrubHeaderPath(String? rawUrl) {
    if (rawUrl == null || rawUrl.trim().isEmpty) return '';
    final u = Uri.tryParse(rawUrl.trim());
    if (u == null) return '';
    return scrubUriForTrace(u);
  }

  static bool _isSameOrigin(Uri target, Map<String, String>? headers) {
    final ref = headers?['Referer'] ?? headers?['referer'];
    if (ref == null || ref.trim().isEmpty) return false;
    final refUri = Uri.tryParse(ref.trim());
    if (refUri == null || !refUri.hasAuthority) return false;
    return refUri.scheme == target.scheme &&
        refUri.host.toLowerCase() == target.host.toLowerCase() &&
        refUri.port == target.port;
  }

  static bool _hasHeaderCaseInsensitive(Map<String, String> map, String name) {
    final low = name.toLowerCase();
    return map.keys.any((k) => k.toLowerCase() == low);
  }

  static Map<String, String> _documentNavHeaders(
    Uri uri,
    Map<String, String>? callerHeaders, {
    bool isFormPost = false,
  }) {
    final out = <String, String>{...?callerHeaders};
    final sameOrigin = _isSameOrigin(uri, out);
    if (!_hasHeaderCaseInsensitive(out, 'Upgrade-Insecure-Requests')) {
      out['Upgrade-Insecure-Requests'] = '1';
    }
    if (!_hasHeaderCaseInsensitive(out, 'Sec-Fetch-Site')) {
      out['Sec-Fetch-Site'] = sameOrigin ? 'same-origin' : 'none';
    }
    if (!_hasHeaderCaseInsensitive(out, 'Sec-Fetch-Mode')) {
      out['Sec-Fetch-Mode'] = 'navigate';
    }
    if (!_hasHeaderCaseInsensitive(out, 'Sec-Fetch-User')) {
      out['Sec-Fetch-User'] = '?1';
    }
    if (!_hasHeaderCaseInsensitive(out, 'Sec-Fetch-Dest')) {
      out['Sec-Fetch-Dest'] = 'document';
    }
    if (isFormPost && !_hasHeaderCaseInsensitive(out, 'Cache-Control')) {
      out['Cache-Control'] = 'max-age=0';
    }
    return out;
  }

  static Map<String, String> _stripRequestOnlyHeaders(
    Map<String, String>? headers,
  ) {
    if (headers == null || headers.isEmpty) return const {};
    const drop = {
      'origin',
      'content-type',
      'content-length',
      'cache-control',
      'x-requested-with',
      'x-microsoftajax',
    };
    final out = <String, String>{};
    for (final entry in headers.entries) {
      if (drop.contains(entry.key.toLowerCase())) continue;
      out[entry.key] = entry.value;
    }
    return out;
  }

  Future<PortalResult<PortalHttpResponse>> _followGet(
    Uri startUri, {
    Map<String, String>? headers,
    int maxHops = 6,
    List<PortalRedirectHop>? initialHops,
    List<PortalSetCookieMeta>? initialSetCookies,
    Uri? traceOriginUri,
    List<String>? initialSentCookies,
    Map<String, int>? initialCookieLengths,
    List<String>? initialSentHeaderNames,
    String? initialSentReferer,
  }) async {
    var uri = startUri;
    final hops = <PortalRedirectHop>[...?initialHops];
    final setCookies = <PortalSetCookieMeta>[...?initialSetCookies];
    final origin = traceOriginUri ?? startUri;
    final navHeaders = _documentNavHeaders(
      uri,
      _stripRequestOnlyHeaders(headers),
    );
    final sentCookies = initialSentCookies ??
        (_cookieJar.cookiesFor(origin).keys.toList()..sort());
    final cookieLengths =
        initialCookieLengths ?? _cookieJar.cookieValueLengthsFor(origin);
    final sentHeaderNames = initialSentHeaderNames ??
        (navHeaders.keys.toList()..sort());
    final sentReferer = initialSentReferer ??
        _scrubHeaderPath(
          navHeaders['Referer'] ?? navHeaders['referer'],
        );

    for (var hop = 0; hop <= maxHops; hop++) {
      if (!_isAllowedUri(uri)) {
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.insecureConnection,
            message: 'Blocked non-HTTPS redirect.',
          ),
        );
      }
      final hopHeaders = hop == 0
          ? navHeaders
          : _documentNavHeaders(uri, _stripRequestOnlyHeaders(headers));
      final res = await _dio.get<String>(
        uri.toString(),
        options: Options(headers: hopHeaders, responseType: ResponseType.plain),
      );
      final status = res.statusCode ?? 0;
      setCookies.addAll(
        LenientCookieJar.inspectSetCookieHeaders(res.headers['set-cookie']),
      );
      if (status >= 300 && status < 400) {
        final loc = res.headers.value('location');
        if (loc == null || loc.isEmpty) {
          return PortalOk(PortalHttpResponse(
            statusCode: status,
            body: res.data ?? '',
            finalUri: uri,
            headers: res.headers.map,
            trace: PortalHttpTrace(
              requestedPath: scrubUriForTrace(origin),
              redirectChain: hops,
              sentCookieNames: sentCookies,
              cookieValueLengths: cookieLengths,
              receivedSetCookies: setCookies,
              sentRefererPath: sentReferer,
              sentHeaderNames: sentHeaderNames,
              responseHeaders: pickSafeResponseHeaders(res.headers.map),
              remoteIp: _lastRemoteIp ?? pinnedIpFor(origin.host),
            ),
          ));
        }
        final nextUri = uri.resolve(loc);
        hops.add(PortalRedirectHop(
          status: status,
          locationPath: scrubUriForTrace(nextUri),
        ));
        uri = nextUri;
        continue;
      }
      return PortalOk(PortalHttpResponse(
        statusCode: status,
        body: res.data ?? '',
        finalUri: uri,
        headers: res.headers.map,
        trace: PortalHttpTrace(
          requestedPath: scrubUriForTrace(origin),
          redirectChain: hops,
          sentCookieNames: sentCookies,
          cookieValueLengths: cookieLengths,
          receivedSetCookies: setCookies,
          sentRefererPath: sentReferer,
          sentHeaderNames: sentHeaderNames,
          responseHeaders: pickSafeResponseHeaders(res.headers.map),
          remoteIp: _lastRemoteIp ?? pinnedIpFor(origin.host),
        ),
      ));
    }
    return const PortalErr(
      PortalFailure(
        code: PortalErrorCode.networkError,
        message: 'Too many redirects.',
      ),
    );
  }

  Future<PortalResult<PortalHttpResponse>> get(
    String pathOrUrl, {
    Map<String, String>? headers,
    bool usePacing = true,
    bool isPageNavigation = false,
  }) {
    return queue.run(() async {
      final uri = _resolve(pathOrUrl);
      if (!_isAllowedUri(uri)) {
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.insecureConnection,
            message: 'HTTPS required.',
          ),
        );
      }
      return _executeWithRetry(() async {
        if (usePacing) {
          if (isPageNavigation) {
            await _pageLimiter.pace();
          } else {
            await _pacer.pace();
          }
        }
        final r = await _followGet(uri, headers: headers);
        if (isPageNavigation && usePacing) {
          _pageLimiter.recordPageLoad();
        }
        if (r.isErr) throw r.failureOrNull!;
        return r.dataOrNull!;
      });
    });
  }

  Future<PortalResult<PortalHttpResponse>> postForm(
    String pathOrUrl,
    Map<String, String> fields, {
    Map<String, String>? headers,
    bool isPageNavigation = false,
  }) {
    return queue.run(() async {
      final uri = _resolve(pathOrUrl);
      if (!_isAllowedUri(uri)) {
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.insecureConnection,
            message: 'HTTPS required.',
          ),
        );
      }
      return _executeWithRetry(() async {
        if (isPageNavigation) {
          await _pageLimiter.pace();
        } else {
          await _pacer.pace();
        }
        final isDeltaAjax = headers != null &&
            _hasHeaderCaseInsensitive(headers, 'X-MicrosoftAjax');
        final postHeaders = isDeltaAjax
            ? <String, String>{
                'Accept': '*/*',
                'Sec-Fetch-Site': 'same-origin',
                'Sec-Fetch-Mode': 'cors',
                'Sec-Fetch-Dest': 'empty',
                ...headers,
              }
            : _documentNavHeaders(uri, headers, isFormPost: true);
        final sentCookies = _cookieJar.cookiesFor(uri).keys.toList()..sort();
        final cookieLengths = _cookieJar.cookieValueLengthsFor(uri);
        final sentHeaderNames = ([
          'Content-Type',
          ...postHeaders.keys,
        ])..sort();
        final sentReferer = _scrubHeaderPath(
          postHeaders['Referer'] ?? postHeaders['referer'],
        );
        final res = await _dio.post<String>(
          uri.toString(),
          data: fields,
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            headers: postHeaders,
            responseType: ResponseType.plain,
          ),
        );
        if (isPageNavigation) {
          _pageLimiter.recordPageLoad();
        }
        final status = res.statusCode ?? 0;
        final setCookies =
            LenientCookieJar.inspectSetCookieHeaders(res.headers['set-cookie']);
        if (status >= 300 && status < 400) {
          final loc = res.headers.value('location');
          if (loc != null && loc.isNotEmpty) {
            final next = uri.resolve(loc);
            // Strip Origin/Content-Type/Cache-Control on redirect GET (browser behavior).
            final redirectHeaders = <String, String>{
              ..._stripRequestOnlyHeaders(headers),
              'Referer': uri.toString(),
            };
            final r = await _followGet(
              next,
              headers: redirectHeaders,
              initialHops: [
                PortalRedirectHop(
                  status: status,
                  locationPath: scrubUriForTrace(next),
                ),
              ],
              initialSetCookies: setCookies,
              traceOriginUri: uri,
              initialSentCookies: sentCookies,
              initialCookieLengths: cookieLengths,
              initialSentHeaderNames: sentHeaderNames,
              initialSentReferer: sentReferer,
            );
            if (r.isErr) throw r.failureOrNull!;
            return r.dataOrNull!;
          }
        }
        return PortalHttpResponse(
          statusCode: status,
          body: res.data ?? '',
          finalUri: uri,
          headers: res.headers.map,
          trace: PortalHttpTrace(
            requestedPath: scrubUriForTrace(uri),
            redirectChain: const [],
            sentCookieNames: sentCookies,
            cookieValueLengths: cookieLengths,
            receivedSetCookies: setCookies,
            sentRefererPath: sentReferer,
            sentHeaderNames: sentHeaderNames,
            responseHeaders: pickSafeResponseHeaders(res.headers.map),
            remoteIp: _lastRemoteIp ?? pinnedIpFor(uri.host),
          ),
        );
      });
    });
  }

  Future<PortalResult<PortalHttpResponse>> postJson(
    String pathOrUrl,
    Map<String, dynamic> body, {
    Map<String, String>? headers,
    bool emptyBody = false,
  }) {
    return queue.run(() async {
      final uri = _resolve(pathOrUrl);
      if (!_isAllowedUri(uri)) {
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.insecureConnection,
            message: 'HTTPS required.',
          ),
        );
      }
      return _executeWithRetry(() async {
        await _pacer.pace();
        final sentCookies = _cookieJar.cookiesFor(uri).keys.toList()..sort();
        final cookieLengths = _cookieJar.cookieValueLengthsFor(uri);
        final originHeader = '${uri.scheme}://${uri.authority}';
        final mergedHeaders = <String, String>{
          'X-Requested-With': 'XMLHttpRequest',
          'Accept': 'application/json, text/javascript, */*; q=0.01',
          'Origin': originHeader,
          'Sec-Fetch-Site': 'same-origin',
          'Sec-Fetch-Mode': 'cors',
          'Sec-Fetch-Dest': 'empty',
          ...?headers,
        };
        final res = await _dio.post<String>(
          uri.toString(),
          data: emptyBody ? '' : jsonEncode(body),
          options: Options(
            contentType: 'application/json; charset=UTF-8',
            headers: mergedHeaders,
            responseType: ResponseType.plain,
          ),
        );
        return PortalHttpResponse(
          statusCode: res.statusCode ?? 0,
          body: res.data ?? '',
          finalUri: res.realUri,
          headers: res.headers.map,
          trace: PortalHttpTrace(
            requestedPath: scrubUriForTrace(uri),
            redirectChain: const [],
            sentCookieNames: sentCookies,
            cookieValueLengths: cookieLengths,
            receivedSetCookies: LenientCookieJar.inspectSetCookieHeaders(
              res.headers['set-cookie'],
            ),
            sentRefererPath: _scrubHeaderPath(
              mergedHeaders['Referer'] ?? mergedHeaders['referer'],
            ),
            sentHeaderNames: ([
              'Content-Type',
              ...mergedHeaders.keys,
            ])..sort(),
            responseHeaders: pickSafeResponseHeaders(res.headers.map),
            remoteIp: _lastRemoteIp ?? pinnedIpFor(uri.host),
          ),
        );
      });
    });
  }

  Future<PortalResult<Uint8List>> getBytes(
    String pathOrUrl, {
    Map<String, String>? headers,
    void Function(PortalHttpTrace trace)? onTrace,
  }) {
    return queue.run(() async {
      final uri = _resolve(pathOrUrl);
      if (!_isAllowedUri(uri)) {
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.insecureConnection,
            message: 'HTTPS required.',
          ),
        );
      }
      try {
        await _pacer.pace();
        final sentCookies = _cookieJar.cookiesFor(uri).keys.toList()..sort();
        final cookieLengths = _cookieJar.cookieValueLengthsFor(uri);
        final imgHeaders = <String, String>{
          'Accept':
              'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8',
          'Sec-Fetch-Site': _isSameOrigin(uri, headers) ? 'same-origin' : 'none',
          'Sec-Fetch-Mode': 'no-cors',
          'Sec-Fetch-Dest': 'image',
          ...?headers,
        };
        final res = await _dio.get<List<int>>(
          uri.toString(),
          options: Options(headers: imgHeaders, responseType: ResponseType.bytes),
        );
        onTrace?.call(PortalHttpTrace(
          requestedPath: scrubUriForTrace(uri),
          redirectChain: const [],
          sentCookieNames: sentCookies,
          cookieValueLengths: cookieLengths,
          receivedSetCookies: LenientCookieJar.inspectSetCookieHeaders(
            res.headers['set-cookie'],
          ),
          sentRefererPath: _scrubHeaderPath(
            imgHeaders['Referer'] ?? imgHeaders['referer'],
          ),
          sentHeaderNames: imgHeaders.keys.toList()..sort(),
          responseHeaders: pickSafeResponseHeaders(res.headers.map),
          remoteIp: _lastRemoteIp ?? pinnedIpFor(uri.host),
        ));
        final bytes = res.data;
        if (bytes == null || bytes.isEmpty) {
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.parseError,
              message: 'Empty CAPTCHA image.',
            ),
          );
        }
        return PortalOk(Uint8List.fromList(bytes));
      } on DioException catch (e) {
        return PortalErr(_mapDioError(e));
      }
    });
  }

  Future<void> clearCookies() async {
    _cookieJar.clear();
    _pinnedIps.clear();
    _lastRemoteIp = null;
    _pageLimiter.reset();
  }

  Future<PortalResult<PortalHttpResponse>> _executeWithRetry(
    Future<PortalHttpResponse> Function() fn,
  ) async {
    final maxAttempts = (bundle.pacing.maxRetries + 1).clamp(1, 4);
    PortalFailure? lastFailure;
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        final response = await fn();
        if (response.statusCode >= 500) {
          lastFailure = PortalFailure(
            code: PortalErrorCode.portalDown,
            statusCode: response.statusCode,
            message: 'CUIMS error (HTTP ${response.statusCode}).',
          );
          if (attempt < maxAttempts) {
            await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
            continue;
          }
          return PortalErr(lastFailure);
        }
        return PortalOk(response);
      } on PortalFailure catch (f) {
        return PortalErr(f);
      } on DioException catch (e) {
        lastFailure = _mapDioError(e);
        final retryable = lastFailure.code == PortalErrorCode.timeout ||
            lastFailure.code == PortalErrorCode.networkError;
        if (retryable && attempt < maxAttempts) {
          await Future<void>.delayed(Duration(milliseconds: 500 * attempt));
          continue;
        }
        return PortalErr(lastFailure);
      } catch (e) {
        return PortalErr(
          PortalFailure(
            code: PortalErrorCode.networkError,
            message: '$e',
          ),
        );
      }
    }
    return PortalErr(
      lastFailure ??
          const PortalFailure(
            code: PortalErrorCode.networkError,
            message: 'Connection failed.',
          ),
    );
  }

  PortalFailure _mapDioError(DioException e) => switch (e.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.receiveTimeout =>
          const PortalFailure(
            code: PortalErrorCode.timeout,
            message: 'CUIMS timed out.',
          ),
        DioExceptionType.badCertificate => const PortalFailure(
            code: PortalErrorCode.insecureConnection,
            message: 'TLS verification failed.',
          ),
        DioExceptionType.cancel => const PortalFailure(
            code: PortalErrorCode.cancelled,
            message: 'Cancelled.',
          ),
        _ => PortalFailure(
            code: PortalErrorCode.networkError,
            statusCode: e.response?.statusCode,
            message: e.error?.toString() ?? e.message ?? 'Network error.',
          ),
      };
}
