import 'dart:typed_data';
import 'package:dio/dio.dart';
import '../core/portal_bundle.dart';
import '../core/portal_result.dart';
import 'operation_queue.dart';
import 'pacer.dart';

class PortalHttpResponse {
  const PortalHttpResponse({
    required this.statusCode,
    required this.body,
    required this.finalUri,
    required this.headers,
  });

  final int statusCode;
  final String body;
  final Uri finalUri;
  final Map<String, List<String>> headers;
}

/// RFC-lenient cookie store needed because CUIMS issues cookie names containing `/`
/// (e.g. `UIMSLoginCookie12/27/2026`), which causes `dart:io` Cookie parsing and
/// `dio_cookie_manager` to throw `FormatException`.
class LenientCookieJar {
  final Map<String, Map<String, String>> _byHost = {};

  void saveFromHeaders(Uri uri, List<String>? setCookieHeaders) {
    if (setCookieHeaders == null || setCookieHeaders.isEmpty) return;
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

      var deleted = value.isEmpty;
      for (final attr in parts.skip(1)) {
        final low = attr.trim().toLowerCase();
        if (low.startsWith('max-age=')) {
          final secs = int.tryParse(low.substring(8).trim());
          if (secs != null && secs <= 0) deleted = true;
        }
      }
      if (deleted) {
        jar.remove(name);
      } else {
        jar[name] = value;
      }
    }
  }

  String cookieHeaderFor(Uri uri) {
    final jar = _byHost[uri.host.toLowerCase()];
    if (jar == null || jar.isEmpty) return '';
    return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  Map<String, String> cookiesFor(Uri uri) =>
      Map<String, String>.unmodifiable(_byHost[uri.host.toLowerCase()] ?? const {});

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
    jar.saveFromHeaders(response.realUri, response.headers['set-cookie']);
    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    final res = err.response;
    if (res != null) {
      jar.saveFromHeaders(res.realUri, res.headers['set-cookie']);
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
    bool allowInsecureLocalhostForTests = false,
  })  : _cookieJar = cookieJar ?? LenientCookieJar(),
        _allowedHosts = allowedHosts?.map((h) => h.toLowerCase()).toSet(),
        _allowInsecureLocalhostForTests = allowInsecureLocalhostForTests,
        _pacer = Pacer(
          minDelayMs: bundle.pacing.minDelayMs,
          jitterMs: bundle.pacing.jitterMs,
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
    _dio.interceptors.add(_LenientCookieInterceptor(_cookieJar));
  }

  final PortalBundle bundle;
  final LenientCookieJar _cookieJar;
  final Dio _dio;
  final Pacer _pacer;
  final Set<String>? _allowedHosts;
  final OperationQueue queue = OperationQueue();
  final bool _allowInsecureLocalhostForTests;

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

  Future<PortalResult<PortalHttpResponse>> _followGet(
    Uri startUri, {
    Map<String, String>? headers,
    int maxHops = 6,
  }) async {
    var uri = startUri;
    for (var hop = 0; hop <= maxHops; hop++) {
      if (!_isAllowedUri(uri)) {
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.insecureConnection,
            message: 'Blocked non-HTTPS redirect.',
          ),
        );
      }
      final res = await _dio.get<String>(
        uri.toString(),
        options: Options(headers: headers, responseType: ResponseType.plain),
      );
      final status = res.statusCode ?? 0;
      if (status >= 300 && status < 400) {
        final loc = res.headers.value('location');
        if (loc == null || loc.isEmpty) {
          return PortalOk(PortalHttpResponse(
            statusCode: status,
            body: res.data ?? '',
            finalUri: uri,
            headers: res.headers.map,
          ));
        }
        uri = uri.resolve(loc);
        continue;
      }
      return PortalOk(PortalHttpResponse(
        statusCode: status,
        body: res.data ?? '',
        finalUri: uri,
        headers: res.headers.map,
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
        if (usePacing) await _pacer.pace();
        final r = await _followGet(uri, headers: headers);
        if (r.isErr) throw r.failureOrNull!;
        return r.dataOrNull!;
      });
    });
  }

  Future<PortalResult<PortalHttpResponse>> postForm(
    String pathOrUrl,
    Map<String, String> fields, {
    Map<String, String>? headers,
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
        final res = await _dio.post<String>(
          uri.toString(),
          data: fields,
          options: Options(
            contentType: Headers.formUrlEncodedContentType,
            headers: headers,
            responseType: ResponseType.plain,
          ),
        );
        final status = res.statusCode ?? 0;
        if (status >= 300 && status < 400) {
          final loc = res.headers.value('location');
          if (loc != null && loc.isNotEmpty) {
            final next = uri.resolve(loc);
            final r = await _followGet(next, headers: {
              'Referer': uri.toString(),
              ...?headers,
            });
            if (r.isErr) throw r.failureOrNull!;
            return r.dataOrNull!;
          }
        }
        return PortalHttpResponse(
          statusCode: status,
          body: res.data ?? '',
          finalUri: uri,
          headers: res.headers.map,
        );
      });
    });
  }

  Future<PortalResult<Uint8List>> getBytes(
    String pathOrUrl, {
    Map<String, String>? headers,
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
        final res = await _dio.get<List<int>>(
          uri.toString(),
          options: Options(headers: headers, responseType: ResponseType.bytes),
        );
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

  Future<void> clearCookies() async => _cookieJar.clear();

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
