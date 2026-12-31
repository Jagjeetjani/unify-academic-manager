import 'dart:convert';
import 'dart:typed_data';
import '../../core/browser_transport.dart';
import '../../core/portal_adapter.dart';
import '../../core/portal_bundle.dart';
import '../../core/portal_capabilities.dart';
import '../../core/portal_result.dart';
import '../../domain/result_grade_calculator.dart';
import '../../models/academic_models.dart';
import '../../net/pacer.dart';
import '../../net/portal_transport.dart';
import '../../webforms/webforms_helper.dart';
import 'cuims_parsers.dart';

/// Live adapter for Chandigarh University Mohali (`https://students.cuchd.in`).
/// Strictly HTTPS-only, FIFO-serialized, rate-paced, and selector-driven via [PortalBundle].
class CuimsMohaliAdapter implements PortalAdapter {
  static const String pinnedHost = 'students.cuchd.in';
  static const Set<String> pinnedHosts = {pinnedHost};

  CuimsMohaliAdapter({
    PortalBundle? bundle,
    PortalTransport? transport,
    this.browserTransport,
    this.debugCapture,
    AspxPageRateLimiter? pageRateLimiter,
  })  : bundle = bundle ?? PortalBundle.cuimsDefault(),
        _pageLimiter = pageRateLimiter ??
            transport?.pageLimiter ??
            AspxPageRateLimiter(
              minGapMs: (bundle ?? PortalBundle.cuimsDefault()).pacing.pageMinDelayMs,
              jitterMs: (bundle ?? PortalBundle.cuimsDefault()).pacing.pageJitterMs,
              windowMs: (bundle ?? PortalBundle.cuimsDefault()).pacing.pageMinDelayMs > 0
                  ? 9500
                  : 0,
              maxPerWindow: 2,
            ),
        _transport = transport ??
            PortalTransport(
              bundle: bundle ?? PortalBundle.cuimsDefault(),
              allowedHosts: pinnedHosts,
              pageRateLimiter: pageRateLimiter,
            ) {
    _parsers = CuimsParsers(this.bundle);
    // Keep pure-Dart transport aligned with the same limiter when created internally.
    if (transport == null && pageRateLimiter == null) {
      _sharedTransportLimiter = _transport.pageLimiter;
    }
  }

  @override
  final PortalBundle bundle;
  final PortalTransport _transport;
  final AspxPageRateLimiter _pageLimiter;
  AspxPageRateLimiter? _sharedTransportLimiter;
  AspxPageRateLimiter get _effectivePageLimiter =>
      _sharedTransportLimiter ?? _pageLimiter;

  /// Optional native headless Chromium transport (Android WebView via MethodChannel).
  /// When null, uses the pure-Dart [PortalTransport] stack (unit tests / background isolate).
  final CuimsBrowserTransport? browserTransport;
  final CuimsDebugCaptureSink? debugCapture;

  String _lastUid = '';
  String _attendanceEncryptedUid = '';
  String _attendanceSession = '';
  String _inferredSemester = '';
  bool _homeVisited = false;
  bool _recoveryAttemptedThisSync = false;
  String _cachedHomeHtml = '';
  String _lastResultsHtml = '';
  String _lastPageUrl = '';
  int? _lastMenuLinkCount;
  final Map<String, String> _dynamicMenuHrefs = {};

  /// True when the last authenticated `.aspx` page lost `Session["Menu"]` (`0` nav links).
  bool get lastSessionPoisoned => _lastMenuLinkCount == 0;
  int? get lastMenuLinkCount => _lastMenuLinkCount;

  static int _countMenuLinks(String html) =>
      RegExp(r'''class\s*=\s*['"][^'"]*a-uims-nav[^'"]*['"]''', caseSensitive: false)
          .allMatches(html)
          .length;

  late final CuimsParsers _parsers;

  Map<String, dynamic>? _traceWithMenuCount(
    PortalHttpTrace? trace,
    String html,
  ) {
    final json = trace?.toJson();
    if (json == null) return null;
    final count = _countMenuLinks(html);
    _lastMenuLinkCount = count;
    json['menuLinkCount'] = count;
    final gap = _effectivePageLimiter.lastGapMs;
    if (gap != null) json['elapsedMsSincePrevAspx'] = gap;
    return json;
  }

  String _endpointFor(String key, String fallback) =>
      _dynamicMenuHrefs[key] ?? bundle.endpoint(key, fallback);

  void _extractDynamicMenu(String homeHtml) {
    final doc = WebFormsHelper.parseHtml(homeHtml);
    final links = doc.querySelectorAll('a.a-uims-nav[href]');
    for (final a in links) {
      final href = (a.attributes['href'] ?? '').trim();
      final label = WebFormsHelper.cleanText(a.text).toLowerCase();
      if (href.isEmpty || href.startsWith('javascript:')) continue;
      final normalized = href.startsWith('/') ? href : '/$href';
      if (label == 'my attendance') {
        _dynamicMenuHrefs['attendance'] = normalized;
      } else if (label == 'my time table') {
        _dynamicMenuHrefs['timetable'] = normalized;
      } else if (label.contains('student marks view regular')) {
        _dynamicMenuHrefs['marks'] = normalized;
      } else if (label.contains('result ( regular )')) {
        _dynamicMenuHrefs['results'] = normalized;
      } else if (label == 'my date sheet') {
        _dynamicMenuHrefs['dateSheet'] = normalized;
      } else if (label.contains('my courses and lecture plan')) {
        _dynamicMenuHrefs['courses'] = normalized;
      } else if (label.contains('accounts statement')) {
        _dynamicMenuHrefs['feeDetails'] = normalized;
      } else if (label.contains('accounts reciept') || label.contains('accounts receipt')) {
        _dynamicMenuHrefs['feeReceipts'] = normalized;
      } else if (normalized.toLowerCase().contains('frmstudenhosteldetails.aspx')) {
        _dynamicMenuHrefs['hostel'] = normalized;
      } else if (label == 'hostel leave') {
        _dynamicMenuHrefs['hostelLeave'] = normalized;
      } else if (label.contains('dll mooc coordinator')) {
        _dynamicMenuHrefs['moocCoordinators'] = normalized;
      }
    }
  }

  String get _homeUrl => Uri.parse(bundle.baseUrl)
      .resolve(bundle.endpoint('studentHome', '/StudentHome.aspx'))
      .toString();

  Map<String, String> get _homeRefererHeaders => {'Referer': _homeUrl};

  @override
  String get portalId => 'cuims_mohali';

  @override
  String get displayName => 'CUIMS (Mohali)';

  @override
  String get baseUrl => bundle.baseUrl;

  @override
  PortalCapabilities get capabilities => const PortalCapabilities();

  String exportCookiesJson() => _transport.cookieJar.toJsonString();

  void _syncCookiesFromBrowser(String rawCookieHeader) {
    if (rawCookieHeader.trim().isEmpty) return;
    final setCookies = rawCookieHeader
        .split(';')
        .map((s) => s.trim())
        .where((s) => s.contains('='))
        .map((pair) => '$pair; Path=/')
        .toList();
    if (setCookies.isNotEmpty) {
      _transport.cookieJar.saveFromHeaders(
        Uri.parse(bundle.baseUrl),
        setCookies,
      );
    }
  }

  void hydrateCookiesJson(String? raw) {
    if (raw != null && raw.isNotEmpty) {
      _transport.cookieJar.loadFromJsonString(raw);
      final bt = browserTransport;
      if (bt != null) {
        final hdr = _transport.cookieJar.cookieHeaderFor(
          Uri.parse(bundle.baseUrl),
        );
        if (hdr.isNotEmpty) {
          bt.hydrateCookies(hdr);
        }
      }
    }
  }

  PortalErrorCode _mapBrowserErrorCode(String? raw) => switch (raw) {
        'invalidCredentials' => PortalErrorCode.invalidCredentials,
        'captchaRejected' => PortalErrorCode.captchaRejected,
        'sessionExpired' => PortalErrorCode.sessionExpired,
        'sessionRefused' => PortalErrorCode.sessionRefused,
        'insecureConnection' => PortalErrorCode.insecureConnection,
        'timeout' => PortalErrorCode.timeout,
        'portalDown' => PortalErrorCode.portalDown,
        'parseError' => PortalErrorCode.parseError,
        _ => PortalErrorCode.networkError,
      };

  /// Sends an authenticated JSON POST to an ASP.NET `[WebMethod]` endpoint.
  Future<PortalResult<String>> postWebMethod(
    String pathOrUrl,
    Map<String, dynamic> body, {
    String? referer,
    bool emptyBody = false,
    String? captureFile,
  }) async {
    final bt = browserTransport;
    if (bt != null) {
      final encodedBody = emptyBody ? '' : jsonEncode(body);
      final wmRes = await bt.postWebMethod(pathOrUrl, encodedBody);
      final finalUri = Uri.parse(bundle.baseUrl).resolve(
        wmRes.finalUrl.isNotEmpty ? wmRes.finalUrl : pathOrUrl,
      );
      if (!wmRes.ok) {
        final msg = wmRes.message ?? 'WebMethod failed.';
        if (captureFile != null) {
          await debugCapture?.updateMeta(captureFile, {'warning': msg});
        }
        return PortalErr(
          PortalFailure(
            code: _mapBrowserErrorCode(wmRes.errorCode),
            message: msg,
          ),
        );
      }
      final expired = wmRes.statusCode == 401 ||
          WebFormsHelper.isLoginPage(wmRes.body, finalUri: finalUri);
      final errored = WebFormsHelper.isErrorPage(wmRes.body, finalUri: finalUri);
      if (captureFile != null) {
        await debugCapture?.saveHtml(
          captureFile,
          statusCode: wmRes.statusCode,
          finalUri: finalUri,
          html: wmRes.body,
          warning: expired
              ? 'Session expired'
              : (errored ? 'Redirected to error.html' : null),
          httpTrace: {
            'transport': 'android_webview',
            'requestedPath': PortalTransport.scrubUriForTrace(finalUri),
          },
        );
      }
      if (expired) {
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.sessionExpired,
            message: 'Your CUIMS session expired. Please sign in again.',
          ),
        );
      }
      if (errored || wmRes.statusCode >= 400) {
        return PortalErr(
          PortalFailure(
            code: PortalErrorCode.portalDown,
            statusCode: wmRes.statusCode,
            message: 'CUIMS endpoint unavailable (HTTP ${wmRes.statusCode}).',
          ),
        );
      }
      return PortalOk(wmRes.body);
    }

    final res = await _transport.postJson(
      pathOrUrl,
      body,
      emptyBody: emptyBody,
      headers: {'Referer': referer ?? _homeUrl},
    );
    if (res.isErr) {
      if (captureFile != null) {
        await debugCapture?.updateMeta(captureFile, {
          'warning': res.failureOrNull?.message,
        });
      }
      return PortalErr(res.failureOrNull!);
    }
    final data = res.dataOrNull!;
    final expired =
        data.statusCode == 401 ||
        WebFormsHelper.isLoginPage(data.body, finalUri: data.finalUri);
    final errored = WebFormsHelper.isErrorPage(data.body, finalUri: data.finalUri);
    if (captureFile != null) {
      await debugCapture?.saveHtml(
        captureFile,
        statusCode: data.statusCode,
        finalUri: data.finalUri,
        html: data.body,
        warning: expired
            ? 'Session expired'
            : (errored ? 'Redirected to error.html' : null),
        httpTrace: data.trace?.toJson(),
      );
    }
    if (expired) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.sessionExpired,
          message: 'Your CUIMS session expired. Please sign in again.',
        ),
      );
    }
    if (errored || data.statusCode >= 400) {
      return PortalErr(
        PortalFailure(
          code: PortalErrorCode.portalDown,
          statusCode: data.statusCode,
          message: 'CUIMS endpoint unavailable (HTTP ${data.statusCode}).',
        ),
      );
    }
    return PortalOk(data.body);
  }

  /// Ensures `StudentHome.aspx` has been visited once in the current session so
  /// CUIMS populates menu/session state before hitting sub-pages.
  Future<PortalResult<void>> _ensureHomeVisited() async {
    if (_homeVisited) return const PortalOk(null);
    final bt = browserTransport;
    if (bt != null) {
      final homeRes = await bt.fetchPage(
        bundle.endpoint('studentHome', '/StudentHome.aspx'),
        waitForSelector: 'a.a-uims-nav',
      );
      if (!homeRes.ok) {
        return PortalErr(
          PortalFailure(
            code: _mapBrowserErrorCode(homeRes.errorCode),
            message: homeRes.message ?? 'Could not load StudentHome.aspx.',
          ),
        );
      }
      final finalUri = Uri.parse(
        homeRes.finalUrl.isNotEmpty ? homeRes.finalUrl : _homeUrl,
      );
      _syncCookiesFromBrowser(homeRes.cookieHeader);
      if (WebFormsHelper.isLoginPage(homeRes.html, finalUri: finalUri)) {
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.sessionExpired,
            message: 'Your CUIMS session expired. Please sign in again.',
          ),
        );
      }
      if (WebFormsHelper.isErrorPage(homeRes.html, finalUri: finalUri)) {
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.portalDown,
            message: 'CUIMS returned error.html for StudentHome.aspx.',
          ),
        );
      }
      _homeVisited = true;
      _cachedHomeHtml = homeRes.html;
      _lastPageUrl = finalUri.toString();
      _extractDynamicMenu(homeRes.html);
      final menuCount = _countMenuLinks(homeRes.html);
      _lastMenuLinkCount = menuCount;
      _effectivePageLimiter.recordPageLoad();
      await debugCapture?.saveHtml(
        'step4_student_home.html',
        statusCode: 200,
        finalUri: finalUri,
        html: homeRes.html,
        httpTrace: {
          'transport': 'android_webview',
          'menuLinkCount': menuCount,
        },
      );
      return const PortalOk(null);
    }
    final res = await _transport.get(
      bundle.endpoint('studentHome', '/StudentHome.aspx'),
      headers: _homeRefererHeaders,
      usePacing: false,
    );
    if (res.isErr) return PortalErr(res.failureOrNull!);
    final data = res.dataOrNull!;
    if (WebFormsHelper.isLoginPage(data.body, finalUri: data.finalUri)) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.sessionExpired,
          message: 'Your CUIMS session expired. Please sign in again.',
        ),
      );
    }
    if (WebFormsHelper.isErrorPage(data.body, finalUri: data.finalUri)) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.portalDown,
          message: 'CUIMS returned error.html for StudentHome.aspx.',
        ),
      );
    }
    _homeVisited = true;
    _cachedHomeHtml = data.body;
    _lastPageUrl = data.finalUri.toString();
    _extractDynamicMenu(data.body);
    _lastMenuLinkCount = _countMenuLinks(data.body);
    _effectivePageLimiter.recordPageLoad();
    return const PortalOk(null);
  }

  /// Executes Step 1 -> Step 2 of CUIMS login, returning the hydrated Step 2 context
  /// (used by both `login()` and the debug-only CAPTCHA sample collector).
  Future<
      PortalResult<
          ({
            Uri step2Uri,
            String step2Html,
            String captchaImgUrl,
          })>> _startTwoStepLogin(String uid) async {
    _lastUid = uid.trim();
    final loginPath = bundle.endpoint('login', '/Login.aspx');

    final initialRes = await _transport.get(loginPath, usePacing: false);
    if (initialRes.isErr) {
      await debugCapture?.updateMeta('step1_login.html', {
        'warning': initialRes.failureOrNull?.message,
      });
      return PortalErr(initialRes.failureOrNull!);
    }
    final step1Data = initialRes.dataOrNull!;
    await debugCapture?.saveHtml(
      'step1_login.html',
      statusCode: step1Data.statusCode,
      finalUri: step1Data.finalUri,
      html: step1Data.body,
      httpTrace: step1Data.trace?.toJson(),
    );
    final doc1 = WebFormsHelper.parseHtml(step1Data.body);
    if (!WebFormsHelper.hasViewState(doc1)) {
      await debugCapture?.updateMeta('step1_login.html', {
        'warning': 'Missing ASP.NET __VIEWSTATE',
      });
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.parseError,
          message: 'Login page did not return ASP.NET ViewState.',
        ),
      );
    }

    final uidField = bundle.selector('loginUserId', 'txtUserId');
    final nextBtn = bundle.selector('loginNextButton', 'btnNext');
    final step1Payload = WebFormsHelper.extractHiddenFields(doc1)
      ..[uidField] = _lastUid
      ..[nextBtn] = 'NEXT';

    final step2Res = await _transport.postForm(
      step1Data.finalUri.toString(),
      step1Payload,
      headers: {
        'Referer': step1Data.finalUri.toString(),
        'Origin': bundle.baseUrl,
      },
    );
    if (step2Res.isErr) {
      await debugCapture?.updateMeta('step2_password.html', {
        'warning': step2Res.failureOrNull?.message,
      });
      return PortalErr(step2Res.failureOrNull!);
    }
    final step2Uri = step2Res.dataOrNull!.finalUri;
    final step2Body = step2Res.dataOrNull!.body;
    final step2Lower = step2Body.toLowerCase();
    final doc2 = WebFormsHelper.parseHtml(step2Body);
    await debugCapture?.saveHtml(
      'step2_password.html',
      statusCode: step2Res.dataOrNull!.statusCode,
      finalUri: step2Uri,
      html: step2Body,
      httpTrace: step2Res.dataOrNull!.trace?.toJson(),
    );

    final captchaImgSel = bundle.selector('captchaImage', '#imgCaptcha');
    final passField = bundle.selector('loginPassword', 'txtLoginPassword');
    final hasPasswordInput =
        doc2.querySelector('input[name="$passField"]') != null ||
            doc2.querySelector('#$passField') != null;
    final imgEl = doc2.querySelector(captchaImgSel);
    final imgSrc = imgEl?.attributes['src']?.trim() ?? '';
    final uidRejected = step2Lower.contains('invalid user') ||
        step2Lower.contains('invalid uid') ||
        step2Lower.contains('user not found') ||
        step2Lower.contains('does not exist') ||
        step2Lower.contains('not registered') ||
        step2Lower.contains('incorrect user') ||
        step2Lower.contains('invalid login');
    if (uidRejected || (!hasPasswordInput && imgSrc.isEmpty)) {
      await debugCapture?.updateMeta('step2_password.html', {
        'warning': 'UID rejected or missing password/CAPTCHA controls',
      });
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.invalidCredentials,
          message: 'CUIMS UID not recognized. Check your UID and try again.',
        ),
      );
    }

    return PortalOk((
      step2Uri: step2Uri,
      step2Html: step2Body,
      captchaImgUrl: imgSrc.isEmpty ? '' : step2Uri.resolve(imgSrc).toString(),
    ));
  }

  /// Performs the real ASP.NET WebForms `__doPostBack('lnkupCaptcha', '')` reload
  /// on Step 2, updating ViewState and returning fresh CAPTCHA bytes + new HTML.
  Future<({Uri step2Uri, String html, String captchaImgUrl, Uint8List? bytes})>
      _reloadCaptchaPostback(Uri currentUri, String currentHtml) async {
    final captchaImgSel = bundle.selector('captchaImage', '#imgCaptcha');
    final doc = WebFormsHelper.parseHtml(currentHtml);
    final payload = WebFormsHelper.buildPostback(doc, eventTarget: 'lnkupCaptcha');
    final res = await _transport.postForm(
      currentUri.toString(),
      payload,
      headers: {
        'Referer': currentUri.toString(),
        'Origin': bundle.baseUrl,
      },
    );
    if (res.isErr) {
      return (step2Uri: currentUri, html: currentHtml, captchaImgUrl: '', bytes: null);
    }
    final nextUri = res.dataOrNull!.finalUri;
    final nextHtml = res.dataOrNull!.body;
    final nextDoc = WebFormsHelper.parseHtml(nextHtml);
    final src = nextDoc.querySelector(captchaImgSel)?.attributes['src']?.trim() ?? '';
    if (src.isEmpty) {
      return (step2Uri: nextUri, html: nextHtml, captchaImgUrl: '', bytes: null);
    }
    final imgUrl = nextUri.resolve(src).toString();
    final bytesRes = await _transport.getBytes(
      imgUrl,
      headers: {'Referer': nextUri.toString()},
    );
    return (
      step2Uri: nextUri,
      html: nextHtml,
      captchaImgUrl: imgUrl,
      bytes: bytesRes.dataOrNull,
    );
  }

  /// Runs LandingPage's startup `ShowLandingPage` WebMethod and submits `bntNavigate`
  /// so the session lands on `/StudentHome.aspx` matching Chrome's exact flow.
  Future<void> _completeLandingHandshake(Uri landingUri, String landingHtml) async {
    final doc = WebFormsHelper.parseHtml(landingHtml);
    final isLanding = landingUri.path.toLowerCase().contains('landingpage.aspx');
    if (isLanding) {
      await _transport.postJson(
        '/LandingPage.aspx/ShowLandingPage',
        const {},
        headers: {'Referer': landingUri.toString()},
      );
    }
    final navBtn = bundle.selector('landingNavigateButton', 'bntNavigate');
    final hasNavBtn = doc.querySelector('input[name="$navBtn"]') != null ||
        doc.querySelector('#$navBtn') != null;
    if (isLanding && hasNavBtn) {
      final navPayload = WebFormsHelper.extractHiddenFields(doc)
        ..[navBtn] = 'Go to Home Page';
      final navRes = await _transport.postForm(
        landingUri.toString(),
        navPayload,
        headers: {
          'Referer': landingUri.toString(),
          'Origin': bundle.baseUrl,
        },
      );
      if (navRes.isOk) {
        final d = navRes.dataOrNull!;
        await debugCapture?.saveHtml(
          'step4_student_home.html',
          statusCode: d.statusCode,
          finalUri: d.finalUri,
          html: d.body,
          httpTrace: _traceWithMenuCount(d.trace, d.body),
        );
        if (!WebFormsHelper.isLoginPage(d.body, finalUri: d.finalUri) &&
            !WebFormsHelper.isErrorPage(d.body, finalUri: d.finalUri)) {
          _homeVisited = true;
          _cachedHomeHtml = d.body;
          _lastPageUrl = d.finalUri.toString();
          _extractDynamicMenu(d.body);
          _effectivePageLimiter.recordPageLoad();
          return;
        }
      }
    }
    final homeRes = await _transport.get(
      bundle.endpoint('studentHome', '/StudentHome.aspx'),
      headers: {'Referer': landingUri.toString()},
      usePacing: false,
    );
    if (homeRes.isOk) {
      final d = homeRes.dataOrNull!;
      await debugCapture?.saveHtml(
        'step4_student_home.html',
        statusCode: d.statusCode,
        finalUri: d.finalUri,
        html: d.body,
        httpTrace: _traceWithMenuCount(d.trace, d.body),
      );
      if (!WebFormsHelper.isLoginPage(d.body, finalUri: d.finalUri) &&
          !WebFormsHelper.isErrorPage(d.body, finalUri: d.finalUri)) {
        _homeVisited = true;
        _cachedHomeHtml = d.body;
        _lastPageUrl = d.finalUri.toString();
        _extractDynamicMenu(d.body);
        _effectivePageLimiter.recordPageLoad();
      }
    }
  }

  /// Debug-only helper: executes Step 1 -> Step 2 and collects up to [count]
  /// CAPTCHA images spaced by [delay] via real `lnkupCaptcha` postbacks.
  /// Never submits a password or logs in.
  Future<PortalResult<List<Uint8List>>> collectCaptchaSamples({
    required String uid,
    int count = 20,
    Duration delay = const Duration(milliseconds: 800),
    void Function(int collected, int total)? onProgress,
  }) async {
    final bt = browserTransport;
    if (bt != null) {
      final step1 = await bt.startLoginStep1(uid);
      if (!step1.ok) {
        return PortalErr(
          PortalFailure(
            code: _mapBrowserErrorCode(step1.errorCode),
            message: step1.message ?? 'CUIMS login failed.',
          ),
        );
      }
      final samples = <Uint8List>[];
      if (step1.captchaBytes != null && step1.captchaBytes!.isNotEmpty) {
        samples.add(step1.captchaBytes!);
        onProgress?.call(samples.length, count);
      }
      for (var i = samples.length; i < count; i++) {
        await Future<void>.delayed(delay);
        final fresh = await bt.reloadCaptcha();
        if (fresh != null && fresh.isNotEmpty) {
          samples.add(fresh);
          onProgress?.call(samples.length, count);
        }
      }
      return PortalOk(samples);
    }

    final start = await _startTwoStepLogin(uid);
    if (start.isErr) return PortalErr(start.failureOrNull!);
    var step2Uri = start.dataOrNull!.step2Uri;
    var step2Html = start.dataOrNull!.step2Html;
    final imgUrl = start.dataOrNull!.captchaImgUrl;
    if (imgUrl.isEmpty) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.parseError,
          message: 'No CAPTCHA image found on Step 2.',
        ),
      );
    }

    final samples = <Uint8List>[];
    final firstRes = await _transport.getBytes(
      imgUrl,
      headers: {'Referer': step2Uri.toString()},
    );
    if (firstRes.isOk) {
      samples.add(firstRes.dataOrNull!);
      onProgress?.call(samples.length, count);
    }

    for (var i = samples.length; i < count; i++) {
      await Future<void>.delayed(delay);
      final reloaded = await _reloadCaptchaPostback(step2Uri, step2Html);
      step2Uri = reloaded.step2Uri;
      step2Html = reloaded.html;
      if (reloaded.bytes != null && reloaded.bytes!.isNotEmpty) {
        samples.add(reloaded.bytes!);
        onProgress?.call(samples.length, count);
      }
    }
    return PortalOk(samples);
  }

  @override
  Future<PortalResult<void>> login(
    PortalCredentials credentials, {
    CaptchaSolver? captchaSolver,
  }) async {
    try {
      _homeVisited = false;
      _cachedHomeHtml = '';
      _lastPageUrl = '';
      _lastMenuLinkCount = null;
      _inferredSemester = '';
      _dynamicMenuHrefs.clear();
      _attendanceEncryptedUid = '';
      _attendanceSession = '';
      _effectivePageLimiter.reset();

      final bt = browserTransport;
      if (bt != null) {
        return _loginViaBrowser(credentials, captchaSolver: captchaSolver);
      }

      final start = await _startTwoStepLogin(credentials.uid);
      if (start.isErr) return PortalErr(start.failureOrNull!);

      var step2Uri = start.dataOrNull!.step2Uri;
      var step2Html = start.dataOrNull!.step2Html;
      var doc2 = WebFormsHelper.parseHtml(step2Html);

      final captchaImgSel = bundle.selector('captchaImage', '#imgCaptcha');
      final passField = bundle.selector('loginPassword', 'txtLoginPassword');
      final captchaField = bundle.selector('loginCaptchaInput', 'txtcaptcha');
      final loginBtn = bundle.selector('loginSubmitButton', 'btnLogin');

      for (var attempt = 1; attempt <= 3; attempt++) {
        final imgEl = doc2.querySelector(captchaImgSel);
        final imgSrc = imgEl?.attributes['src']?.trim();
        String captchaValue = '';
        String? captchaFile;
        var reloadCount = 0;

        if (imgSrc != null && imgSrc.isNotEmpty) {
          if (captchaSolver == null) {
            return const PortalErr(
              PortalFailure(
                code: PortalErrorCode.captchaRequired,
                message: 'CAPTCHA required.',
              ),
            );
          }
          var imgUrl = step2Uri.resolve(imgSrc).toString();
          PortalHttpTrace? captchaTrace;
          final bytesRes = await _transport.getBytes(
            imgUrl,
            headers: {'Referer': step2Uri.toString()},
            onTrace: (t) => captchaTrace = t,
          );
          if (bytesRes.isErr) return PortalErr(bytesRes.failureOrNull!);
          final initialBytes = bytesRes.dataOrNull!;
          final initialExt = WebFormsHelper.detectImageExtension(initialBytes);
          captchaFile = 'captcha_$attempt.${initialExt == 'bin' ? 'jpg' : initialExt}';
          await debugCapture?.saveCaptcha(
            captchaFile,
            initialBytes,
            finalUri: Uri.parse(imgUrl),
            httpTrace: captchaTrace?.toJson(),
          );
          final solved = await captchaSolver.solve(
            CaptchaChallenge(
              imageBytes: initialBytes,
              attempt: attempt,
              previousRejected: attempt > 1,
              onReload: () async {
                final reloaded =
                    await _reloadCaptchaPostback(step2Uri, step2Html);
                step2Uri = reloaded.step2Uri;
                step2Html = reloaded.html;
                doc2 = WebFormsHelper.parseHtml(step2Html);
                if (reloaded.captchaImgUrl.isNotEmpty) {
                  imgUrl = reloaded.captchaImgUrl;
                }
                if (reloaded.bytes != null && reloaded.bytes!.isNotEmpty) {
                  reloadCount++;
                  final ext = WebFormsHelper.detectImageExtension(reloaded.bytes!);
                  final reloadName =
                      'captcha_${attempt}_reload_$reloadCount.${ext == 'bin' ? 'jpg' : ext}';
                  captchaFile = reloadName;
                  await debugCapture?.saveCaptcha(
                    reloadName,
                    reloaded.bytes!,
                    finalUri: Uri.parse(imgUrl),
                  );
                }
                return reloaded.bytes;
              },
            ),
          );
          if (solved == null || solved.trim().isEmpty) {
            if (captchaFile != null) {
              await debugCapture?.updateMeta(captchaFile!, {
                'captchaSucceeded': false,
                'warning': 'Cancelled by user',
              });
            }
            return const PortalErr(
              PortalFailure(
                code: PortalErrorCode.cancelled,
                message: 'Cancelled.',
              ),
            );
          }
          captchaValue = solved.trim();
        }

        final payload = WebFormsHelper.extractHiddenFields(doc2)
          ..[passField] = credentials.password
          ..[captchaField] = captchaValue
          ..[loginBtn] = 'LOGIN';

        final loginRes = await _transport.postForm(
          step2Uri.toString(),
          payload,
          headers: {
            'Referer': step2Uri.toString(),
            'Origin': bundle.baseUrl,
          },
        );
        if (loginRes.isErr) {
          if (captchaFile != null) {
            await debugCapture?.updateMeta(captchaFile!, {
              'captchaSucceeded': false,
              'warning': loginRes.failureOrNull?.message,
            });
          }
          return PortalErr(loginRes.failureOrNull!);
        }
        final resData = loginRes.dataOrNull!;
        final body = resData.body;
        final lower = body.toLowerCase();

        await debugCapture?.saveHtml(
          'step3_home.html',
          statusCode: resData.statusCode,
          finalUri: resData.finalUri,
          html: body,
          httpTrace: resData.trace?.toJson(),
        );

        if (!WebFormsHelper.isLoginPage(body, finalUri: resData.finalUri) &&
            !WebFormsHelper.isErrorPage(body, finalUri: resData.finalUri)) {
          if (captchaFile != null) {
            await debugCapture?.updateMeta(captchaFile!, {
              'captchaSucceeded': true,
            });
          }
          await _completeLandingHandshake(resData.finalUri, body);
          return const PortalOk(null);
        }

        if (lower.contains('invalid captcha') || lower.contains('wrong captcha')) {
          if (captchaFile != null) {
            await debugCapture?.updateMeta(captchaFile!, {
              'captchaSucceeded': false,
              'warning': 'Invalid CAPTCHA',
            });
          }
          final prevSrc = doc2.querySelector(captchaImgSel)?.attributes['src']?.trim();
          step2Uri = resData.finalUri;
          step2Html = body;
          doc2 = WebFormsHelper.parseHtml(body);
          if (attempt == 3) {
            return const PortalErr(
              PortalFailure(
                code: PortalErrorCode.captchaRejected,
                message: 'Invalid CAPTCHA (3 attempts).',
              ),
            );
          }
          // Guarantee a fresh CAPTCHA image via lnkupCaptcha if CUIMS returned the same src.
          final nextSrc = doc2.querySelector(captchaImgSel)?.attributes['src']?.trim();
          if (nextSrc == null || nextSrc.isEmpty || nextSrc == prevSrc) {
            final reloaded = await _reloadCaptchaPostback(step2Uri, step2Html);
            step2Uri = reloaded.step2Uri;
            step2Html = reloaded.html;
            doc2 = WebFormsHelper.parseHtml(step2Html);
          }
          continue;
        }

        if (lower.contains('invalid user') ||
            lower.contains('wrong password') ||
            lower.contains('incorrect')) {
          if (captchaFile != null) {
            await debugCapture?.updateMeta(captchaFile!, {
              'warning': 'Credentials rejected after CAPTCHA submit',
            });
          }
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.invalidCredentials,
              message: 'Invalid CUIMS UID or password.',
            ),
          );
        }

        if (captchaFile != null) {
          await debugCapture?.updateMeta(captchaFile!, {
            'captchaSucceeded': false,
            'warning': 'Session refused (still on login page)',
          });
        }
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.sessionRefused,
            message: 'CUIMS rejected the sign-in attempt. Check credentials or try later.',
          ),
        );
      }

      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.captchaRejected,
          message: 'Unable to verify CAPTCHA.',
        ),
      );
    } finally {
      await debugCapture?.flushSummary();
    }
  }

  Future<PortalResult<void>> _loginViaBrowser(
    PortalCredentials credentials, {
    CaptchaSolver? captchaSolver,
  }) async {
    final bt = browserTransport!;
    _lastUid = credentials.uid.trim();
    final step1 = await bt.startLoginStep1(_lastUid);
    if (step1.html.isNotEmpty) {
      await debugCapture?.saveHtml(
        'step2_password.html',
        statusCode: step1.ok ? 200 : 0,
        finalUri: Uri.parse(
          step1.step2Url.isNotEmpty ? step1.step2Url : '${bundle.baseUrl}/Login.aspx',
        ),
        html: step1.html,
        warning: step1.ok ? null : step1.message,
        httpTrace: const {'transport': 'android_webview'},
      );
    }
    if (!step1.ok) {
      return PortalErr(
        PortalFailure(
          code: _mapBrowserErrorCode(step1.errorCode),
          message: step1.message ?? 'CUIMS UID step failed.',
        ),
      );
    }

    var currentCaptcha = step1.captchaBytes;
    var step2Url = step1.step2Url;
    for (var attempt = 1; attempt <= 3; attempt++) {
      String captchaValue = '';
      String? captchaFile;
      var reloadCount = 0;

      final cap = currentCaptcha;
      if (cap != null && cap.isNotEmpty) {
        if (captchaSolver == null) {
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.captchaRequired,
              message: 'CAPTCHA required.',
            ),
          );
        }
        final ext = WebFormsHelper.detectImageExtension(cap);
        captchaFile = 'captcha_$attempt.${ext == 'bin' ? 'png' : ext}';
        await debugCapture?.saveCaptcha(
          captchaFile,
          cap,
          finalUri: Uri.parse(
            step2Url.isNotEmpty ? step2Url : '${bundle.baseUrl}/GenerateCaptcha.aspx',
          ),
          httpTrace: const {'transport': 'android_webview'},
        );
        final solved = await captchaSolver.solve(
          CaptchaChallenge(
            imageBytes: cap,
            attempt: attempt,
            previousRejected: attempt > 1,
            onReload: () async {
              final fresh = await bt.reloadCaptcha();
              if (fresh != null && fresh.isNotEmpty) {
                currentCaptcha = fresh;
                reloadCount++;
                final rExt = WebFormsHelper.detectImageExtension(fresh);
                captchaFile =
                    'captcha_${attempt}_reload_$reloadCount.${rExt == 'bin' ? 'png' : rExt}';
                await debugCapture?.saveCaptcha(
                  captchaFile!,
                  fresh,
                  finalUri: Uri.parse('${bundle.baseUrl}/GenerateCaptcha.aspx'),
                  httpTrace: const {'transport': 'android_webview'},
                );
              }
              return fresh;
            },
          ),
        );
        if (solved == null || solved.trim().isEmpty) {
          if (captchaFile != null) {
            await debugCapture?.updateMeta(captchaFile!, {
              'captchaSucceeded': false,
              'warning': 'Cancelled by user',
            });
          }
          return const PortalErr(
            PortalFailure(code: PortalErrorCode.cancelled, message: 'Cancelled.'),
          );
        }
        captchaValue = solved.trim();
      }

      final step2 = await bt.submitLoginStep2(
        password: credentials.password,
        captchaText: captchaValue,
      );
      if (step2.ok) {
        if (captchaFile != null) {
          await debugCapture?.updateMeta(captchaFile!, {'captchaSucceeded': true});
        }
        final homeUri = Uri.parse(
          step2.finalUrl.isNotEmpty ? step2.finalUrl : _homeUrl,
        );
        if (step2.html.isNotEmpty) {
          _homeVisited = true;
          _cachedHomeHtml = step2.html;
          _lastPageUrl = homeUri.toString();
          _extractDynamicMenu(step2.html);
          final menuCount = _countMenuLinks(step2.html);
          _lastMenuLinkCount = menuCount;
          _effectivePageLimiter.recordPageLoad();
          await debugCapture?.saveHtml(
            'step4_student_home.html',
            statusCode: 200,
            finalUri: homeUri,
            html: step2.html,
            httpTrace: {
              'transport': 'android_webview',
              'menuLinkCount': menuCount,
            },
          );
        }
        _syncCookiesFromBrowser(step2.cookieHeader);
        return const PortalOk(null);
      }

      final errCode = _mapBrowserErrorCode(step2.errorCode);
      if (captchaFile != null) {
        await debugCapture?.updateMeta(captchaFile!, {
          'captchaSucceeded': false,
          'warning': step2.message ?? step2.errorCode,
        });
      }
      if (errCode == PortalErrorCode.captchaRejected) {
        if (attempt == 3) {
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.captchaRejected,
              message: 'Invalid CAPTCHA (3 attempts).',
            ),
          );
        }
        final nextCap = step2.captchaBytes;
        step2Url = step2.finalUrl.isNotEmpty ? step2.finalUrl : step2Url;
        currentCaptcha = (nextCap == null || nextCap.isEmpty)
            ? await bt.reloadCaptcha()
            : nextCap;
        continue;
      }
      return PortalErr(
        PortalFailure(
          code: errCode,
          message: step2.message ?? 'CUIMS rejected the sign-in attempt.',
        ),
      );
    }

    return const PortalErr(
      PortalFailure(
        code: PortalErrorCode.captchaRejected,
        message: 'Unable to verify CAPTCHA.',
      ),
    );
  }

  /// NEVER calls GET /Login.aspx (which clears ASP.NET_SessionId).
  /// Uses the lightweight `CUBITMessages` WebMethod with `GET /StudentHome.aspx` fallback.
  @override
  Future<bool> hasValidSession() async {
    final bt = browserTransport;
    if (bt != null) {
      final wmRes = await bt.postWebMethod(
        '/StudentHome.aspx/CUBITMessages',
        '{"Type":"c"}',
      );
      if (wmRes.ok &&
          wmRes.statusCode == 200 &&
          wmRes.body.contains('"d"') &&
          !WebFormsHelper.isLoginPage(wmRes.body)) {
        return true;
      }
      final gapMs = await _effectivePageLimiter.pace();
      final home = await bt.fetchPage(
        bundle.endpoint('studentHome', '/StudentHome.aspx'),
      );
      _effectivePageLimiter.recordPageLoad();
      final homeUri = Uri.parse(
        home.finalUrl.isNotEmpty ? home.finalUrl : _homeUrl,
      );
      final valid = home.ok &&
          !WebFormsHelper.isLoginPage(home.html, finalUri: homeUri) &&
          !WebFormsHelper.isErrorPage(home.html, finalUri: homeUri);
      if (valid) {
        _homeVisited = true;
        _cachedHomeHtml = home.html;
        _syncCookiesFromBrowser(home.cookieHeader);
        if (gapMs != null) {
          _lastMenuLinkCount = _countMenuLinks(home.html);
        }
      }
      return valid;
    }
    final wmRes = await _transport.postJson(
      '/StudentHome.aspx/CUBITMessages',
      const {'Type': 'c'},
      headers: _homeRefererHeaders,
    );
    if (wmRes.isOk) {
      final d = wmRes.dataOrNull!;
      if (d.statusCode == 200 &&
          d.body.contains('"d"') &&
          !WebFormsHelper.isLoginPage(d.body, finalUri: d.finalUri)) {
        return true;
      }
    }
    final homeRes = await _transport.get(
      bundle.endpoint('studentHome', '/StudentHome.aspx'),
      usePacing: false,
    );
    if (homeRes.isErr) return false;
    final data = homeRes.dataOrNull!;
    final valid = !WebFormsHelper.isLoginPage(data.body, finalUri: data.finalUri) &&
        !WebFormsHelper.isErrorPage(data.body, finalUri: data.finalUri);
    if (valid) _homeVisited = true;
    return valid;
  }

  @override
  Future<void> logout() async {
    _homeVisited = false;
    _cachedHomeHtml = '';
    _lastPageUrl = '';
    _lastMenuLinkCount = null;
    _inferredSemester = '';
    _dynamicMenuHrefs.clear();
    _attendanceEncryptedUid = '';
    _attendanceSession = '';
    _effectivePageLimiter.reset();
    await browserTransport?.clearSession();
    await _transport.clearCookies();
  }

  Future<PortalResult<String>> _fetchAuthenticatedHtml(
    String endpointKey,
    String fallback, {
    String? captureFile,
    bool ensureHome = true,
    String? waitForSelector,
    int extraWaitMs = 0,
  }) async {
    final bt = browserTransport;
    if (bt != null) {
      final endpointPath = _endpointFor(endpointKey, fallback);
      final gapMs = await _effectivePageLimiter.pace();
      final pageRes = await bt.fetchPage(
        endpointPath,
        waitForSelector: waitForSelector,
        extraWaitMs: extraWaitMs,
      );
      // Record completion time too so a slow server response never shortens
      // the cool-off gap before the next .aspx request.
      _effectivePageLimiter.recordPageLoad();
      final finalUri = Uri.parse(bundle.baseUrl).resolve(
        pageRes.finalUrl.isNotEmpty ? pageRes.finalUrl : endpointPath,
      );
      if (!pageRes.ok) {
        final msg = pageRes.message ?? 'WebView page fetch failed.';
        if (captureFile != null) {
          await debugCapture?.saveHtml(
            captureFile,
            statusCode: 0,
            finalUri: finalUri,
            html: pageRes.html,
            warning: msg,
            httpTrace: {
              'transport': 'android_webview',
              'requestedPath': PortalTransport.scrubUriForTrace(finalUri),
              if (gapMs != null) 'elapsedMsSincePrevAspx': gapMs,
            },
          );
        }
        return PortalErr(
          PortalFailure(
            code: _mapBrowserErrorCode(pageRes.errorCode),
            message: msg,
          ),
        );
      }
      _syncCookiesFromBrowser(pageRes.cookieHeader);
      final expired = WebFormsHelper.isLoginPage(pageRes.html, finalUri: finalUri);
      final errored = WebFormsHelper.isErrorPage(pageRes.html, finalUri: finalUri);
      final menuCount = _countMenuLinks(pageRes.html);
      if (!expired && !errored) {
        _lastMenuLinkCount = menuCount;
        _lastPageUrl = finalUri.toString();
      } else if (errored) {
        _lastMenuLinkCount = 0;
      }
      if (captureFile != null) {
        await debugCapture?.saveHtml(
          captureFile,
          statusCode: 200,
          finalUri: finalUri,
          html: pageRes.html,
          warning: expired
              ? 'Redirected to login page (session expired)'
              : (errored ? 'Redirected to CUIMS error.html' : null),
          httpTrace: {
            'transport': 'android_webview',
            'requestedPath': endpointPath.contains('?type=')
                ? endpointPath
                : PortalTransport.scrubUriForTrace(
                    Uri.parse(bundle.baseUrl).resolve(endpointPath),
                  ),
            'menuLinkCount': menuCount,
            if (gapMs != null) 'elapsedMsSincePrevAspx': gapMs,
          },
        );
      }
      if (expired) {
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.sessionExpired,
            message: 'Your CUIMS session expired. Please sign in again.',
          ),
        );
      }
      if (errored) {
        return PortalErr(
          PortalFailure(
            code: PortalErrorCode.portalDown,
            message: 'CUIMS returned an error page for $endpointKey.',
          ),
        );
      }
      return PortalOk(pageRes.html);
    }

    if (ensureHome && endpointKey != 'studentHome') {
      final homeCheck = await _ensureHomeVisited();
      if (homeCheck.isErr) return PortalErr(homeCheck.failureOrNull!);
    }
    final endpointPath = _endpointFor(endpointKey, fallback);
    final refererUrl = _lastPageUrl.isNotEmpty ? _lastPageUrl : _homeUrl;
    var res = await _transport.get(
      endpointPath,
      headers: {'Referer': refererUrl},
      isPageNavigation: true,
    );
    if (res.isErr) {
      if (captureFile != null) {
        await debugCapture?.updateMeta(captureFile, {
          'warning': res.failureOrNull?.message,
        });
      }
      return PortalErr(res.failureOrNull!);
    }
    var data = res.dataOrNull!;
    var errored = WebFormsHelper.isErrorPage(data.body, finalUri: data.finalUri);
    var expired = WebFormsHelper.isLoginPage(data.body, finalUri: data.finalUri);
    var menuZero = !expired && !errored && _countMenuLinks(data.body) == 0;
    bool? recoveredViaLanding;
    var retried = false;

    // One-shot LandingPage recovery handshake if menu dropped or CUIMS returned
    // /error.html while CUBITMessages confirms the ASP.NET session is still valid.
    if ((errored || menuZero) &&
        !expired &&
        !_recoveryAttemptedThisSync &&
        endpointKey != 'studentHome') {
      _recoveryAttemptedThisSync = true;
      final sessionAlive = await _isSessionAliveFast();
      if (sessionAlive) {
        retried = true;
        await Future<void>.delayed(const Duration(milliseconds: 4000));
        final landingRes = await _transport.get(
          bundle.endpoint('landing', '/LandingPage.aspx'),
          headers: {'Referer': _homeUrl},
          isPageNavigation: true,
        );
        if (landingRes.isOk &&
            !WebFormsHelper.isLoginPage(
              landingRes.dataOrNull!.body,
              finalUri: landingRes.dataOrNull!.finalUri,
            )) {
          await _completeLandingHandshake(
            landingRes.dataOrNull!.finalUri,
            landingRes.dataOrNull!.body,
          );
        }
        final retryRes = await _transport.get(
          endpointPath,
          headers: {'Referer': _homeUrl},
          isPageNavigation: true,
        );
        if (retryRes.isOk) {
          res = retryRes;
          data = retryRes.dataOrNull!;
          errored = WebFormsHelper.isErrorPage(data.body, finalUri: data.finalUri);
          expired = WebFormsHelper.isLoginPage(data.body, finalUri: data.finalUri);
          recoveredViaLanding =
              !errored && !expired && _countMenuLinks(data.body) > 0;
        } else {
          recoveredViaLanding = false;
        }
      }
    }

    if (!expired && !errored && data.statusCode < 400) {
      _lastPageUrl = data.finalUri.toString();
    } else if (errored) {
      _lastMenuLinkCount = 0;
    }
    if (captureFile != null) {
      final traceJson = _traceWithMenuCount(data.trace, data.body);
      if (retried && traceJson != null) {
        traceJson['retriedAfterError'] = true;
      }
      if (recoveredViaLanding != null && traceJson != null) {
        traceJson['recoveredViaLanding'] = recoveredViaLanding;
      }
      await debugCapture?.saveHtml(
        captureFile,
        statusCode: data.statusCode,
        finalUri: data.finalUri,
        html: data.body,
        warning: expired
            ? 'Redirected to login page (session expired)'
            : (errored
                ? 'Redirected to CUIMS error.html${recoveredViaLanding == false ? " (recovery failed)" : ""}'
                : (recoveredViaLanding == true
                    ? 'Recovered via LandingPage handshake'
                    : null)),
        httpTrace: traceJson,
      );
    }
    if (expired) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.sessionExpired,
          message: 'Your CUIMS session expired. Please sign in again.',
        ),
      );
    }
    if (errored || data.statusCode >= 400) {
      return PortalErr(
        PortalFailure(
          code: PortalErrorCode.portalDown,
          statusCode: data.statusCode,
          message: 'CUIMS returned an error page for $endpointKey.',
        ),
      );
    }
    return PortalOk(data.body);
  }

  Future<bool> _isSessionAliveFast() async {
    final wmRes = await _transport.postJson(
      '/StudentHome.aspx/CUBITMessages',
      const {'Type': 'c'},
      headers: _homeRefererHeaders,
    );
    if (wmRes.isOk) {
      final d = wmRes.dataOrNull!;
      if (d.statusCode == 200 &&
          d.body.contains('"d"') &&
          !WebFormsHelper.isLoginPage(d.body, finalUri: d.finalUri)) {
        return true;
      }
    }
    return false;
  }

  Future<PortalResult<T>> _parseWithCapture<T>(
    String captureFile,
    T Function() parseFn,
    int Function(T value) countFn,
  ) async {
    try {
      final parsed = parseFn();
      await debugCapture?.updateMeta(captureFile, {
        'parsedCount': countFn(parsed),
      });
      return PortalOk(parsed);
    } catch (e) {
      await debugCapture?.updateMeta(captureFile, {
        'parsedCount': 0,
        'warning': 'Parser exception: $e',
      });
      return PortalErr(
        PortalFailure(
          code: PortalErrorCode.parseError,
          message: 'Parser error on $captureFile: $e',
        ),
      );
    }
  }

  @override
  Future<PortalResult<StudentProfile>> fetchProfile() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'profile',
      '/frmStudentProfile.aspx',
      captureFile: 'profile.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'profile.html',
      () => _parsers.parseProfile(htmlRes.dataOrNull!, fallbackUid: _lastUid),
      (p) => p.name.isNotEmpty ? 1 : 0,
    );
  }

  @override
  Future<PortalResult<List<SubjectAttendance>>> fetchAttendance() async {
    const defaultAttendanceUrl =
        '/frmStudentCourseWiseAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw==';
    final htmlRes = await _fetchAuthenticatedHtml(
      'attendance',
      defaultAttendanceUrl,
      captureFile: 'attendance.html',
      waitForSelector: '#SortTable tr:nth-child(2)',
      extraWaitMs: browserTransport != null ? 1000 : 0,
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    final html = htmlRes.dataOrNull!;

    final params = _parsers.extractAttendanceReportParams(html);
    if (params != null) {
      _attendanceEncryptedUid = params.encryptedUid;
      _attendanceSession = params.sessionCode;
      final wmRes = await postWebMethod(
        '/frmStudentCourseWiseAttendanceSummary.aspx/GetReport',
        {'UID': params.encryptedUid, 'Session': params.sessionCode},
        referer: Uri.parse(bundle.baseUrl)
            .resolve(bundle.endpoint('attendance', defaultAttendanceUrl))
            .toString(),
        captureFile: 'attendance_getreport.json',
      );
      if (wmRes.isOk) {
        // Capture semester from GetReport JSON if present (for StudentProfile fallback).
        try {
          final dec = jsonDecode(wmRes.dataOrNull!);
          final d = dec is Map<String, dynamic> ? dec['d'] : dec;
          final rows = d is String ? jsonDecode(d) : d;
          if (rows is List && rows.isNotEmpty && rows.first is Map) {
            final sem = (rows.first as Map)['Semester']?.toString().trim() ?? '';
            if (sem.isNotEmpty && sem != '0') _inferredSemester = sem;
          }
        } catch (_) {}
        final parsed = await _parseWithCapture(
          'attendance_getreport.json',
          () => _parsers.parseAttendanceJson(wmRes.dataOrNull!),
          (list) => list.length,
        );
        if (parsed.isOk && parsed.dataOrNull!.isNotEmpty) {
          return parsed;
        }
      }
    }

    // Fallback to #SortTable HTML layout if WebMethod payload wasn't available.
    return _parseWithCapture(
      'attendance.html',
      () => _parsers.parseAttendance(html),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<List<LectureEntry>>> fetchFullAttendanceReport() async {
    return const PortalOk([]);
  }

  /// Fetches date-wise lecture history lazily for a single subject using
  /// `POST /frmStudentCourseWiseAttendanceSummary.aspx/GetFullReport`.
  @override
  Future<PortalResult<List<LectureEntry>>> fetchSubjectLectures(
    SubjectAttendance subject, {
    String captureFile = 'attendance_getfullreport.json',
  }) async {
    if (subject.encryptCode.isEmpty) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.unsupported,
          message: 'Detailed attendance token unavailable. Refresh Attendance first.',
        ),
      );
    }
    if (_attendanceEncryptedUid.isEmpty || _attendanceSession.isEmpty) {
      await fetchAttendance();
    }
    if (_attendanceEncryptedUid.isEmpty || _attendanceSession.isEmpty) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.parseError,
          message: 'Attendance session parameters not found.',
        ),
      );
    }
    final referer = Uri.parse(bundle.baseUrl)
        .resolve(
          bundle.endpoint(
            'attendance',
            '/frmStudentCourseWiseAttendanceSummary.aspx?type=etgkYfqBdH1fSfc255iYGw==',
          ),
        )
        .toString();
    final wmRes = await postWebMethod(
      '/frmStudentCourseWiseAttendanceSummary.aspx/GetFullReport',
      {
        'course': subject.encryptCode,
        'UID': _attendanceEncryptedUid,
        'fromDate': '0',
        'toDate': '0',
        'type': 'All',
        'Session': _attendanceSession,
      },
      referer: referer,
      captureFile: captureFile,
    );
    if (wmRes.isErr) return PortalErr(wmRes.failureOrNull!);
    return _parseWithCapture(
      captureFile,
      () => _parsers.parseFullAttendanceReportJson(
        wmRes.dataOrNull!,
        subjectCode: subject.subjectCode,
      ),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<List<TimetableSlot>>> fetchTimetable() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'timetable',
      '/frmMyTimeTable.aspx',
      captureFile: 'timetable.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'timetable.html',
      () => _parsers.parseTimetable(htmlRes.dataOrNull!),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<List<SubjectMarks>>> fetchMarks({
    bool captureDropdownSample = false,
  }) async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'marks',
      '/frmStudentMarksView.aspx',
      captureFile: 'marks.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    final initialHtml = htmlRes.dataOrNull!;
    final initialMarks = _parsers.parseMarks(initialHtml);
    if (initialMarks.isNotEmpty) {
      await debugCapture?.updateMeta('marks.html', {
        'parsedCount': initialMarks.length,
      });
      return PortalOk(initialMarks);
    }

    // If current session has no marks yet, trigger MicrosoftAjax UpdatePanel Delta POST
    // on the most recent alternate session (e.g. PreviousSession-26271).
    final doc = WebFormsHelper.parseHtml(initialHtml);
    final ddlSel = bundle.selector(
      'marksSessionDropdown',
      '#ContentPlaceHolder1_wucStudentMarksView_ddlCAndPSession',
    );
    final ddlEl = doc.querySelector(ddlSel);
    final ddlName = ddlEl?.attributes['name'] ??
        r'ctl00$ContentPlaceHolder1$wucStudentMarksView$ddlCAndPSession';
    final options = WebFormsHelper.extractSelectOptions(doc, ddlSel);
    final currentVal = ddlEl?.querySelector('option[selected]')?.attributes['value'] ?? '';
    final targetSessions = options.keys.where((k) => k != currentVal && k.isNotEmpty).toList();

    for (final sessionId in targetSessions.take(2)) {
      if (browserTransport != null) {
        // ASP.NET UpdatePanel postbacks execute the full page lifecycle inside
        // UIMS.Master and count toward CUIMS's 3-in-5s burst tripwire!
        final gapMs = await _effectivePageLimiter.pace();
        final switched = await browserTransport!.selectDropdownAndWait(
          selectCss: ddlSel,
          optionValue: sessionId,
          waitMs: 2500,
        );
        _effectivePageLimiter.recordPageLoad();
        if (!switched.ok) continue;
        final swUri = Uri.parse(
          switched.finalUrl.isNotEmpty
              ? switched.finalUrl
              : '${bundle.baseUrl}/frmStudentMarksView.aspx',
        );
        if (WebFormsHelper.isLoginPage(switched.html, finalUri: swUri)) {
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.sessionExpired,
              message: 'Your CUIMS session expired. Please sign in again.',
            ),
          );
        }
        if (WebFormsHelper.isErrorPage(switched.html, finalUri: swUri)) {
          _lastMenuLinkCount = 0;
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.portalDown,
              message: 'CUIMS returned error.html for marks session switch.',
            ),
          );
        }
        final swMenuCount = _countMenuLinks(switched.html);
        _lastMenuLinkCount = swMenuCount;
        final sampleFile = captureDropdownSample
            ? 'marks_after_dropdown.html'
            : 'marks_switched_$sessionId.html';
        await debugCapture?.saveHtml(
          sampleFile,
          statusCode: 200,
          finalUri: swUri,
          html: switched.html,
          httpTrace: {
            'transport': 'android_webview',
            'menuLinkCount': swMenuCount,
            if (gapMs != null) 'elapsedMsSincePrevAspx': gapMs,
          },
        );
        final parsed = _parsers.parseMarks(switched.html);
        if (parsed.isNotEmpty) {
          final tagged = parsed
              .map((m) => m.semester.isEmpty
                  ? SubjectMarks(
                      subjectCode: m.subjectCode,
                      subjectName: m.subjectName,
                      semester: 'Session $sessionId',
                      components: m.components,
                    )
                  : m)
              .toList();
          await debugCapture?.updateMeta(sampleFile, {
            'parsedCount': tagged.length,
          });
          return PortalOk(tagged);
        }
        if (captureDropdownSample) {
          await debugCapture?.updateMeta(sampleFile, {'parsedCount': 0});
          break;
        }
        continue;
      }

      final payload = WebFormsHelper.buildPostback(
        doc,
        eventTarget: ddlName,
        overrides: {
          r'ctl00$ScriptManager1':
              '${r"ctl00$ContentPlaceHolder1$wucStudentMarksView$UP1"}|$ddlName',
          ddlName: sessionId,
          '__ASYNCPOST': 'true',
        },
      );
      final deltaRes = await _transport.postForm(
        bundle.endpoint('marks', '/frmStudentMarksView.aspx'),
        payload,
        headers: {
          'Referer': Uri.parse(bundle.baseUrl)
              .resolve(bundle.endpoint('marks', '/frmStudentMarksView.aspx'))
              .toString(),
          'Origin': bundle.baseUrl,
          'X-MicrosoftAjax': 'Delta=true',
          'X-Requested-With': 'XMLHttpRequest',
        },
        isPageNavigation: true,
      );
      if (deltaRes.isErr) continue;
      final deltaBody = deltaRes.dataOrNull!.body;
      final deltaRedirect = WebFormsHelper.extractDeltaRedirect(deltaBody);
      await debugCapture?.saveHtml(
        'marks_delta_$sessionId.txt',
        statusCode: deltaRes.dataOrNull!.statusCode,
        finalUri: deltaRes.dataOrNull!.finalUri,
        html: deltaBody,
        warning: deltaRedirect != null ? 'UpdatePanel pageRedirect: $deltaRedirect' : null,
        httpTrace: deltaRes.dataOrNull!.trace?.toJson(),
      );
      if (deltaRedirect != null) {
        final redirLow = deltaRedirect.toLowerCase();
        if (redirLow.contains('login.aspx')) {
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.sessionExpired,
              message: 'Your CUIMS session expired. Please sign in again.',
            ),
          );
        }
        return PortalErr(
          PortalFailure(
            code: PortalErrorCode.portalDown,
            message: 'CUIMS redirected marks request to $deltaRedirect.',
          ),
        );
      }
      final parsed = _parsers.parseMarksFromDelta(deltaBody);
      if (parsed.isNotEmpty) {
        await debugCapture?.updateMeta('marks_delta_$sessionId.txt', {
          'parsedCount': parsed.length,
        });
        return PortalOk(parsed);
      }
    }

    await debugCapture?.updateMeta('marks.html', {'parsedCount': 0});
    return const PortalOk([]);
  }

  @override
  Future<PortalResult<List<SemesterResult>>> fetchResults() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'results',
      '/result.aspx',
      captureFile: 'results.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    _lastResultsHtml = htmlRes.dataOrNull!;
    return _parseWithCapture(
      'results.html',
      () => _parsers.parseResults(_lastResultsHtml),
      (list) => list.length,
    );
  }

  Future<PortalResult<({String body, Uri finalUri})>> _postResultForm(
    Map<String, String> payload,
  ) async {
    final path = _endpointFor('results', '/result.aspx');
    final baseUri = Uri.parse(bundle.baseUrl);
    final targetUri = baseUri.resolve(path);
    final encoded = WebFormsHelper.encodeFormBody(payload);

    if (browserTransport != null) {
      await _effectivePageLimiter.pace();
      try {
        final res = await browserTransport!.postForm(path, encoded);
        if (!res.ok) {
          return PortalErr(
            PortalFailure(
              code: _mapBrowserErrorCode(res.errorCode),
              message: res.message ?? 'CUIMS result postback failed.',
            ),
          );
        }
        final finalUri = Uri.tryParse(res.finalUrl) ?? targetUri;
        if (WebFormsHelper.isLoginPage(res.body, finalUri: finalUri)) {
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.sessionExpired,
              message: 'Your CUIMS session expired. Please sign in again.',
            ),
          );
        }
        if (WebFormsHelper.isErrorPage(res.body, finalUri: finalUri)) {
          _lastMenuLinkCount = 0;
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.portalDown,
              message: 'CUIMS returned error.html for result query.',
            ),
          );
        }
        _lastMenuLinkCount = _countMenuLinks(res.body);
        return PortalOk((body: res.body, finalUri: finalUri));
      } finally {
        _effectivePageLimiter.recordPageLoad();
      }
    }

    final postRes = await _transport.postForm(
      path,
      payload,
      headers: {
        'Referer': targetUri.toString(),
        'Origin': bundle.baseUrl,
      },
      isPageNavigation: true,
    );
    if (postRes.isErr) return PortalErr(postRes.failureOrNull!);
    final resp = postRes.dataOrNull!;
    if (WebFormsHelper.isLoginPage(resp.body, finalUri: resp.finalUri)) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.sessionExpired,
          message: 'Your CUIMS session expired. Please sign in again.',
        ),
      );
    }
    if (WebFormsHelper.isErrorPage(resp.body, finalUri: resp.finalUri)) {
      _lastMenuLinkCount = 0;
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.portalDown,
          message: 'CUIMS returned error.html for result query.',
        ),
      );
    }
    _lastMenuLinkCount = _countMenuLinks(resp.body);
    return PortalOk((body: resp.body, finalUri: resp.finalUri));
  }

  /// Fetches Session-mode results (`Regular`, `Reappear`, `Improvement`, etc.)
  /// from `result.aspx` via rate-limited ASP.NET WebForms postbacks.
  ///
  /// - [fullScan] == `false` (`incremental`): scans latest 2 admission-relevant
  ///   sessions plus any relevant session missing from [cachedSessions].
  /// - [fullScan] == `true`: scans every admission-relevant session.
  Future<PortalResult<List<SessionResultEntry>>> fetchSessionResults({
    String uid = '',
    bool fullScan = false,
    Set<String> cachedSessions = const {},
    String? initialResultsHtml,
    void Function(String stage, int done, int total)? onProgress,
  }) async {
    final typeSel = bundle.selector(
      'resultTypeDropdown',
      '#ContentPlaceHolder1_wucResult1_ddlResultType',
    );
    final sessionSel = bundle.selector(
      'resultSessionDropdown',
      '#ContentPlaceHolder1_wucResult1_ddlSession',
    );
    final categorySel = bundle.selector(
      'resultCategoryDropdown',
      '#ContentPlaceHolder1_wucResult1_ddlCategory',
    );
    final showBtnSel = bundle.selector(
      'resultShowButton',
      '#ContentPlaceHolder1_wucResult1_btnShowResult',
    );

    var seedHtml = initialResultsHtml ?? _lastResultsHtml;
    if (seedHtml.isEmpty ||
        WebFormsHelper.parseHtml(seedHtml).querySelector(typeSel) == null) {
      final htmlRes = await _fetchAuthenticatedHtml(
        'results',
        '/result.aspx',
        captureFile: 'results.html',
      );
      if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
      seedHtml = htmlRes.dataOrNull!;
      _lastResultsHtml = seedHtml;
    }

    var currentDoc = WebFormsHelper.parseHtml(seedHtml);
    final typeEl = currentDoc.querySelector(typeSel);
    if (typeEl == null) return const PortalOk([]);
    final typeName = typeEl.attributes['name'] ??
        r'ctl00$ContentPlaceHolder1$wucResult1$ddlResultType';
    final typeOpts = WebFormsHelper.extractSelectOptions(currentDoc, typeSel);
    final sessionTypeVal = typeOpts.entries
        .firstWhere(
          (e) =>
              e.key.toLowerCase() == 'session' ||
              e.value.toLowerCase() == 'session',
          orElse: () => const MapEntry('Session', 'Session'),
        )
        .key;

    // Step 2: Switch Result Type -> Session.
    onProgress?.call('Loading available sessions...', 0, 1);
    final switchTypePayload = WebFormsHelper.buildFormStatePostback(
      currentDoc,
      eventTarget: typeName,
      overrides: {typeName: sessionTypeVal},
    );
    final typeRes = await _postResultForm(switchTypePayload);
    if (typeRes.isErr) return PortalErr(typeRes.failureOrNull!);
    currentDoc = WebFormsHelper.parseHtml(typeRes.dataOrNull!.body);

    // Step 3: Filter Session dropdown by admission year & mode.
    final rawSessions = WebFormsHelper.extractSelectOptions(currentDoc, sessionSel);
    final resolvedUid = uid.trim().isNotEmpty ? uid.trim() : _lastUid;
    final targets = ResultGradeCalculator.selectTargetSessions(
      rawSessions,
      uid: resolvedUid,
      fullScan: fullScan,
      cachedSessionLabels: cachedSessions,
    );
    if (targets.isEmpty) return const PortalOk([]);

    final collected = <SessionResultEntry>[];
    final seenFingerprints = <String>{};
    for (var sIdx = 0; sIdx < targets.length; sIdx++) {
      final sessionEntry = targets[sIdx];
      final sessionVal = sessionEntry.key;
      final sessionLabel = sessionEntry.value;
      onProgress?.call(
        'Checking $sessionLabel (${sIdx + 1}/${targets.length})...',
        sIdx,
        targets.length,
      );

      final sessEl = currentDoc.querySelector(sessionSel);
      final sessName = sessEl?.attributes['name'] ??
          r'ctl00$ContentPlaceHolder1$wucResult1$ddlSession';
      final selectSessionPayload = WebFormsHelper.buildFormStatePostback(
        currentDoc,
        eventTarget: sessName,
        overrides: {
          typeName: sessionTypeVal,
          sessName: sessionVal,
        },
      );
      final sessRes = await _postResultForm(selectSessionPayload);
      if (sessRes.isErr) return PortalErr(sessRes.failureOrNull!);
      currentDoc = WebFormsHelper.parseHtml(sessRes.dataOrNull!.body);

      // Step 4: Dynamically read available Category options for this Session.
      final catEl = currentDoc.querySelector(categorySel);
      final catName = catEl?.attributes['name'] ??
          r'ctl00$ContentPlaceHolder1$wucResult1$ddlCategory';
      final rawCats = catEl != null
          ? WebFormsHelper.extractSelectOptions(currentDoc, categorySel)
          : const <String, String>{};
      final validCats = rawCats.entries.where((e) {
        final v = e.key.trim().toLowerCase();
        final t = e.value.trim().toLowerCase();
        return v.isNotEmpty &&
            t.isNotEmpty &&
            v != '0' &&
            v != '-1' &&
            !v.contains('select') &&
            !t.contains('select');
      }).toList();

      final categoriesToQuery = validCats.isNotEmpty
          ? validCats
          : const [MapEntry('', 'Regular')];

      for (final cat in categoriesToQuery) {
        final btnEl = currentDoc.querySelector(showBtnSel);
        final btnName = btnEl?.attributes['name'] ??
            r'ctl00$ContentPlaceHolder1$wucResult1$btnShowResult';
        final btnVal = btnEl?.attributes['value']?.trim().isNotEmpty == true
            ? btnEl!.attributes['value']!.trim()
            : 'Show Result';

        final showPayload = WebFormsHelper.buildFormStatePostback(
          currentDoc,
          eventTarget: '',
          eventArgument: '',
          overrides: {
            typeName: sessionTypeVal,
            sessName: sessionVal,
            if (catEl != null && cat.key.isNotEmpty) catName: cat.key,
            btnName: btnVal,
          },
        );
        final showRes = await _postResultForm(showPayload);
        if (showRes.isErr) return PortalErr(showRes.failureOrNull!);
        final showHtml = showRes.dataOrNull!.body;
        currentDoc = WebFormsHelper.parseHtml(showHtml);

        final parsedEntries = _parsers.parseSessionResults(
          showHtml,
          session: sessionLabel,
          category: cat.value,
        );
        final freshEntries = parsedEntries
            .where((e) => seenFingerprints.add(e.contentFingerprint))
            .toList();
        if (freshEntries.isNotEmpty) {
          collected.addAll(freshEntries);
        }
      }
    }

    onProgress?.call('Done', targets.length, targets.length);
    return PortalOk(collected);
  }

  @override
  Future<PortalResult<List<ExamScheduleEntry>>> fetchDateSheet({
    String category = 'Regular',
  }) async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'dateSheet',
      '/frmStudentDatesheet.aspx',
      captureFile: 'datesheet.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'datesheet.html',
      () => _parsers.parseDateSheet(htmlRes.dataOrNull!, category: category),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<List<CourseInfo>>> fetchCourses() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'courses',
      '/frmMyCourse.aspx',
      captureFile: 'courses.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'courses.html',
      () => _parsers.parseCourses(htmlRes.dataOrNull!),
      (list) => list.length,
    );
  }

  /// Downloads a course's Lecture Plan PDF on-demand via the headless Chromium
  /// WebView using ASP.NET postback (`btnDownloadLP`), strictly gated by
  /// [AspxPageRateLimiter] and supporting one-shot silent OCR re-login.
  Future<PortalResult<Uint8List>> fetchLecturePlanPdf(
    String courseCode, {
    String coursePlanUrl = '',
    Future<bool> Function()? onSessionPoisoned,
  }) async {
    if (browserTransport == null) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.portalDown,
          message: 'Lecture plan download requires the Android WebView session.',
        ),
      );
    }

    final parsed = parseLecturePlanUri(
      coursePlanUrl,
      fallbackCode: courseCode,
    );

    Future<PortalResult<Uint8List>> attempt() async {
      await _effectivePageLimiter.pace();
      try {
        final res = await browserTransport!.downloadLecturePlanPdf(
          courseCode: parsed.courseCode,
          eventTarget: parsed.eventTarget,
          eventArg: parsed.eventArg,
        );
        if (!res.ok || res.bytes == null) {
          final rawCode = (res.errorCode ?? '').trim().toUpperCase();
          if (rawCode == 'NO_PDF_UPLOADED') {
            return PortalErr(
              PortalFailure(
                code: PortalErrorCode.parseError,
                message: res.message ?? 'No lecture plan PDF uploaded for this course yet.',
              ),
            );
          }
          if (rawCode == 'SESSION_EXPIRED') {
            return PortalErr(
              PortalFailure(
                code: PortalErrorCode.sessionExpired,
                message: res.message ?? 'Session expired.',
              ),
            );
          }
          if (rawCode == 'HTTP_ERROR') {
            return PortalErr(
              PortalFailure(
                code: PortalErrorCode.portalDown,
                message: res.message ?? 'CUIMS failed to return the lecture plan PDF.',
              ),
            );
          }
          return PortalErr(
            PortalFailure(
              code: _mapBrowserErrorCode(res.errorCode),
              message: res.message ?? 'Could not download lecture plan PDF.',
            ),
          );
        }
        final bytes = res.bytes!;
        if (!isValidPdfBytes(bytes)) {
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.parseError,
              message: 'Lecture plan PDF not uploaded yet.',
            ),
          );
        }
        return PortalOk(bytes);
      } finally {
        _effectivePageLimiter.recordPageLoad();
      }
    }

    var res = await attempt();
    if (res.isErr &&
        res.failureOrNull?.code == PortalErrorCode.sessionExpired &&
        onSessionPoisoned != null) {
      final recovered = await onSessionPoisoned();
      if (recovered) {
        res = await attempt();
      }
    }
    return res;
  }

  @override
  Future<PortalResult<FeeSummary>> fetchFeeStatements() async {
    final detailsRes = await _fetchAuthenticatedHtml(
      'feeDetails',
      '/frmAccountStudentDetails.aspx',
      captureFile: 'fees.html',
    );
    if (detailsRes.isErr) return PortalErr(detailsRes.failureOrNull!);
    final receiptsRes = await _fetchAuthenticatedHtml(
      'feeReceipts',
      '/frmAccountsStudentReceiptList.aspx',
      captureFile: 'fees_receipts.html',
    );
    if (receiptsRes.isErr) return PortalErr(receiptsRes.failureOrNull!);
    return _parseWithCapture(
      'fees_receipts.html',
      () => _parsers.parseFeeStatements(detailsRes.dataOrNull!, receiptsRes.dataOrNull!),
      (f) => f.receipts.length,
    );
  }

  /// Normal sync fetches fast Hostel Leave history only.
  /// Duty Leave (~13s SSR with 2,000+ events) is fetched lazily via [fetchDutyLeaves].
  @override
  Future<PortalResult<List<LeaveRecord>>> fetchLeaves() async {
    final hostelLeaveRes = await _fetchAuthenticatedHtml(
      'hostelLeave',
      '/frmStudentHostelLeave.aspx',
      captureFile: 'hostel_leave.html',
    );
    if (hostelLeaveRes.isErr) return PortalErr(hostelLeaveRes.failureOrNull!);
    return _parseWithCapture(
      'hostel_leave.html',
      () => _parsers.parseHostelLeaves(hostelLeaveRes.dataOrNull!),
      (list) => list.length,
    );
  }

  /// On-demand Duty Leave loader (kept out of full sync because CUIMS renders 2,000+ event options).
  Future<PortalResult<List<LeaveRecord>>> fetchDutyLeaves() async {
    final res = await _fetchAuthenticatedHtml(
      'dutyLeave',
      '/frmStudentApplyDutyLeave.aspx',
      captureFile: 'leaves_duty.html',
    );
    if (res.isErr) return PortalErr(res.failureOrNull!);
    return _parseWithCapture(
      'leaves_duty.html',
      () => _parsers.parseLeaves(res.dataOrNull!, leaveType: 'Duty Leave'),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<HostelInfo>> fetchHostelDetails() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'hostel',
      '/frmStudenHostelDetails.aspx',
      captureFile: 'hostel.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'hostel.html',
      () => _parsers.parseHostel(htmlRes.dataOrNull!),
      (h) => h.isAllocated ? 1 : 0,
    );
  }

  @override
  Future<PortalResult<List<NoticeItem>>> fetchNotices() async {
    String homeHtml = _cachedHomeHtml;
    if (homeHtml.isEmpty) {
      final homeRes = await _fetchAuthenticatedHtml(
        'studentHome',
        '/StudentHome.aspx',
        captureFile: 'notices.html',
        ensureHome: false,
      );
      if (homeRes.isErr) return PortalErr(homeRes.failureOrNull!);
      homeHtml = homeRes.dataOrNull!;
      _homeVisited = true;
      _cachedHomeHtml = homeHtml;
      _extractDynamicMenu(homeHtml);
    } else {
      await debugCapture?.saveHtml(
        'notices.html',
        statusCode: 200,
        finalUri: Uri.parse(_homeUrl),
        html: homeHtml,
        warning: 'Reused StudentHome HTML from post-login handshake',
      );
    }

    final items = <NoticeItem>[];
    final annRes = await postWebMethod(
      '/StudentHome.aspx/DisplayAnnouncements',
      const {'Category': 'ALL', 'PageNumber': '1', 'FilterText': ''},
      captureFile: 'announcements_webmethod.json',
    );
    if (annRes.isOk) {
      try {
        final parsed = _parsers.parseAnnouncementsWebMethod(annRes.dataOrNull!);
        items.addAll(parsed);
        await debugCapture?.updateMeta('announcements_webmethod.json', {
          'parsedCount': parsed.length,
        });
      } catch (e) {
        await debugCapture?.updateMeta('announcements_webmethod.json', {
          'warning': 'Parser exception: $e',
        });
      }
    }

    final msgRes = await postWebMethod(
      '/StudentHome.aspx/DisplayStudentMyMessages',
      const {},
      captureFile: 'messages_webmethod.json',
    );
    if (msgRes.isOk) {
      try {
        final parsed = _parsers.parseStudentMessagesWebMethod(msgRes.dataOrNull!);
        items.addAll(parsed);
        await debugCapture?.updateMeta('messages_webmethod.json', {
          'parsedCount': parsed.length,
        });
      } catch (e) {
        await debugCapture?.updateMeta('messages_webmethod.json', {
          'warning': 'Parser exception: $e',
        });
      }
    }

    if (!items.any((n) => n.category.toLowerCase() == 'important')) {
      final fallbackMsgs = _parsers.parseImportantMessagesHtml(homeHtml);
      for (var i = 0; i < fallbackMsgs.length; i++) {
        final body = fallbackMsgs[i];
        items.add(NoticeItem(
          id: 'imp_home_$i',
          title: body.length > 72 ? '${body.substring(0, 72)}...' : body,
          body: body,
          date: '',
          category: 'Important',
        ));
      }
    }
    if (items.isEmpty) {
      items.addAll(_parsers.parseNotices(homeHtml));
    }
    await debugCapture?.updateMeta('notices.html', {'parsedCount': items.length});
    return PortalOk(items);
  }

  @override
  Future<PortalResult<List<MoocCoordinator>>> fetchMoocCoordinators() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'moocCoordinators',
      '/frmDLLMOOCCoordinatorList.aspx',
      captureFile: 'moocs.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'moocs.html',
      () => _parsers.parseMoocCoordinators(htmlRes.dataOrNull!),
      (list) => list.length,
    );
  }

  /// Fetches a live rotating hostel mess meal barcode token (`GetBarcode` + `Barcode.ashx`).
  /// Strictly memory-only: never writes tokens or barcode images to disk/debug captures.
  @override
  Future<PortalResult<MessBarcodeToken>> fetchMessBarcode() async {
    final messPath = bundle.endpoint('messBarcode', '/frmStudentHostelMessEntry.aspx');
    final messUrl = Uri.parse(bundle.baseUrl).resolve(messPath).toString();
    final wmRes = await postWebMethod(
      '$messPath/GetBarcode',
      const {},
      referer: messUrl,
      emptyBody: true,
    );
    if (wmRes.isErr) return PortalErr(wmRes.failureOrNull!);

    Map<String, dynamic> d;
    try {
      final decoded = jsonDecode(wmRes.dataOrNull!) as Map<String, dynamic>;
      final inner = decoded['d'];
      if (inner is Map<String, dynamic>) {
        d = inner;
      } else if (inner is String) {
        d = jsonDecode(inner) as Map<String, dynamic>;
      } else {
        throw const FormatException('Unexpected GetBarcode payload.');
      }
    } catch (e) {
      return PortalErr(
        PortalFailure(
          code: PortalErrorCode.parseError,
          message: 'Could not parse mess barcode response: $e',
        ),
      );
    }

    final expired = d['sessionExpired'] as bool? ?? false;
    if (expired) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.sessionExpired,
          message: 'Session expired. Sign in again to refresh your mess barcode.',
        ),
      );
    }

    final code = (d['code'] ?? '').toString().trim();
    if (code.isEmpty) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.parseError,
          message: 'Mess barcode token was empty.',
        ),
      );
    }
    final validSeconds = ((d['validSeconds'] as num?)?.toInt() ?? 12).clamp(5, 60);
    final ts = DateTime.now().millisecondsSinceEpoch;
    final imgPath = '/Barcode.ashx?code=${Uri.encodeQueryComponent(code)}&t=$ts';
    final Uint8List imageBytes;
    if (browserTransport != null) {
      final binRes = await browserTransport!.fetchBinary(imgPath);
      if (!binRes.ok || binRes.bytes == null || binRes.bytes!.isEmpty) {
        return PortalErr(
          PortalFailure(
            code: _mapBrowserErrorCode(binRes.errorCode),
            message: binRes.message ?? 'Could not fetch mess barcode image.',
          ),
        );
      }
      imageBytes = binRes.bytes!;
    } else {
      final imgRes = await _transport.getBytes(
        imgPath,
        headers: {'Referer': messUrl},
      );
      if (imgRes.isErr) return PortalErr(imgRes.failureOrNull!);
      imageBytes = imgRes.dataOrNull!;
    }

    return PortalOk(
      MessBarcodeToken(
        code: code,
        validSeconds: validSeconds,
        sessionExpired: false,
        fetchedAtUtc: DateTime.now().toUtc(),
        imageBytes: imageBytes,
      ),
    );
  }

  /// Fast core daily-driver sync (3-step login/refresh):
  /// 1. `StudentHome` WebMethods (`DisplaySubjectDetails`, `DisplayAnnouncements`, `DisplayStudentMyMessages`)
  /// 2. `Attendance` (`?type=...` + `GetReport` JSON)
  /// 3. `Timetable` (`frmMyTimeTable.aspx`)
  /// 4. `Profile` (`frmStudentProfile.aspx` — skipped when already cached for the same UID)
  /// Preserves all other cached tabs untouched for on-demand loading.
  Future<PortalResult<AcademicSnapshot>> fetchCoreSnapshot({
    AcademicSnapshot? previousSnapshot,
    SyncProgressCallback? onProgress,
  }) async {
    _recoveryAttemptedThisSync = false;
    const total = 4;
    final warnings = <String>[];

    onProgress?.call('Initializing CUIMS session (1/$total)...', 0, total);
    final homeInit = await _ensureHomeVisited();
    if (homeInit.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(homeInit.failureOrNull!);
    }

    List<SubjectAttendance> homeFallbackAttendance = const [];
    final subjRes = await postWebMethod(
      '/StudentHome.aspx/DisplaySubjectDetails',
      const {},
      captureFile: 'subject_details_webmethod.json',
    );
    if (subjRes.isOk) {
      try {
        final parsedSubj = _parsers.parseSubjectDetailsWebMethod(subjRes.dataOrNull!);
        if (_inferredSemester.isEmpty && parsedSubj.semester.isNotEmpty) {
          _inferredSemester = parsedSubj.semester;
        }
        homeFallbackAttendance = parsedSubj.subjects;
        await debugCapture?.updateMeta('subject_details_webmethod.json', {
          'parsedCount': parsedSubj.subjects.length,
        });
      } catch (_) {}
    }

    onProgress?.call('Syncing attendance (2/$total)...', 1, total);
    final attendanceRes = await fetchAttendance();
    if (attendanceRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(attendanceRes.failureOrNull!);
    }
    var attendance = attendanceRes.dataOrNull ?? previousSnapshot?.attendance ?? const [];
    if (attendanceRes.isErr) {
      warnings.add(
        previousSnapshot?.attendance.isNotEmpty == true
            ? 'Attendance kept cached (${attendanceRes.failureOrNull?.message})'
            : 'Attendance unavailable (${attendanceRes.failureOrNull?.message})',
      );
    }
    if (attendance.isEmpty && homeFallbackAttendance.isNotEmpty) {
      attendance = homeFallbackAttendance;
    }

    onProgress?.call('Syncing timetable (3/$total)...', 2, total);
    final timetableRes = await fetchTimetable();
    if (timetableRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(timetableRes.failureOrNull!);
    }
    final timetable = timetableRes.dataOrNull ?? previousSnapshot?.timetable ?? const [];
    if (timetableRes.isErr) {
      warnings.add(
        previousSnapshot?.timetable.isNotEmpty == true
            ? 'Timetable kept cached (${timetableRes.failureOrNull?.message})'
            : 'Timetable unavailable (${timetableRes.failureOrNull?.message})',
      );
    }

    onProgress?.call('Syncing profile & notices (4/$total)...', 3, total);
    StudentProfile? profile = previousSnapshot?.profile;
    final hasCachedProfile = profile != null &&
        profile.name.isNotEmpty &&
        (_lastUid.isEmpty || profile.uid.toUpperCase() == _lastUid.toUpperCase());
    if (!hasCachedProfile) {
      final profileRes = await fetchProfile();
      if (profileRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
        return PortalErr(profileRes.failureOrNull!);
      }
      if (profileRes.isOk) {
        profile = profileRes.dataOrNull;
      } else {
        warnings.add('Profile unavailable (${profileRes.failureOrNull?.message})');
      }
    }
    profile ??= StudentProfile(uid: _lastUid, name: _lastUid);
    final semNum = int.tryParse(profile.semester.replaceAll(RegExp(r'[^\d]'), '')) ?? 0;
    if (semNum <= 0) {
      if (_inferredSemester.isNotEmpty) {
        profile = profile.copyWith(semester: _inferredSemester);
      } else if (previousSnapshot?.results.isNotEmpty == true) {
        final maxSem = previousSnapshot!.results
            .map((r) => int.tryParse(r.semester.replaceAll(RegExp(r'[^\d]'), '')) ?? 0)
            .fold<int>(0, (a, b) => a > b ? a : b);
        if (maxSem > 0) profile = profile.copyWith(semester: '${maxSem + 1}');
      }
    }

    final noticesRes = await fetchNotices();
    final notices = noticesRes.dataOrNull ?? previousSnapshot?.notices ?? const [];

    await debugCapture?.flushSummary();
    onProgress?.call('Done', total, total);
    return PortalOk(
      AcademicSnapshot(
        portalId: portalId,
        fetchedAt: DateTime.now(),
        profile: profile,
        attendance: attendance,
        lectures: previousSnapshot?.lectures ?? const [],
        timetable: timetable,
        marks: previousSnapshot?.marks ?? const [],
        results: previousSnapshot?.results ?? const [],
        dateSheet: previousSnapshot?.dateSheet ?? const [],
        courses: previousSnapshot?.courses ?? const [],
        feeSummary: previousSnapshot?.feeSummary,
        leaves: previousSnapshot?.leaves ?? const [],
        hostel: previousSnapshot?.hostel,
        notices: notices,
        moocCoordinators: previousSnapshot?.moocCoordinators ?? const [],
        syncWarnings: warnings,
      ),
    );
  }

  @override
  Future<PortalResult<AcademicSnapshot>> fetchFullSnapshot({
    AcademicSnapshot? previousSnapshot,
    SyncProgressCallback? onProgress,
    Future<bool> Function()? onSessionPoisoned,
  }) async {
    _recoveryAttemptedThisSync = false;
    var midRunRenewalUsed = false;
    const total = 11;
    final warnings = <String>[];

    Future<PortalResult<T>> guardSection<T>(
      String label,
      int step,
      Future<PortalResult<T>> Function() loader,
    ) async {
      onProgress?.call('Syncing $label ($step/$total)...', step - 1, total);
      try {
        var r = await loader();
        final hitPoison =
            (r.failureOrNull?.code == PortalErrorCode.portalDown && lastSessionPoisoned) ||
                r.failureOrNull?.code == PortalErrorCode.sessionExpired;
        if (hitPoison && !midRunRenewalUsed && onSessionPoisoned != null) {
          midRunRenewalUsed = true;
          onProgress?.call('Renewing CUIMS session ($step/$total)...', step - 1, total);
          final renewed = await onSessionPoisoned();
          if (renewed) {
            r = await loader();
          }
        }
        return r;
      } catch (e) {
        return PortalErr(
          PortalFailure(
            code: PortalErrorCode.parseError,
            message: 'Failed parsing $label: $e',
          ),
        );
      }
    }

    T keepOr<T>(
      String label,
      PortalResult<T> res,
      T? previous,
      T fallback,
    ) {
      if (res.isOk) return res.dataOrNull as T;
      final msg = res.failureOrNull?.message ?? 'sync failed';
      warnings.add(
        previous != null ? '$label kept cached ($msg)' : '$label unavailable ($msg)',
      );
      return previous ?? fallback;
    }

    // Ensure StudentHome.aspx menu HTML has been loaded once, then fetch
    // DisplaySubjectDetails as a fast fallback attendance table.
    onProgress?.call('Initializing CUIMS session (1/$total)...', 0, total);
    final homeInit = await _ensureHomeVisited();
    if (homeInit.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(homeInit.failureOrNull!);
    }

    List<SubjectAttendance> homeFallbackAttendance = const [];
    final subjRes = await postWebMethod(
      '/StudentHome.aspx/DisplaySubjectDetails',
      const {},
      captureFile: 'subject_details_webmethod.json',
    );
    if (subjRes.isOk) {
      try {
        final parsedSubj = _parsers.parseSubjectDetailsWebMethod(subjRes.dataOrNull!);
        if (_inferredSemester.isEmpty && parsedSubj.semester.isNotEmpty) {
          _inferredSemester = parsedSubj.semester;
        }
        homeFallbackAttendance = parsedSubj.subjects;
        await debugCapture?.updateMeta('subject_details_webmethod.json', {
          'parsedCount': parsedSubj.subjects.length,
        });
      } catch (_) {}
    }

    // Prioritize highest-value student tabs right after StudentHome.aspx:
    // 1. attendance -> 2. results -> 3. marks -> 4. timetable -> 5. profile -> rest.
    final attendanceRes = await guardSection('attendance', 2, fetchAttendance);
    if (attendanceRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(attendanceRes.failureOrNull!);
    }
    var attendance = keepOr(
      'Attendance',
      attendanceRes,
      previousSnapshot?.attendance,
      const <SubjectAttendance>[],
    );
    if (attendance.isEmpty && homeFallbackAttendance.isNotEmpty) {
      attendance = homeFallbackAttendance;
    }

    final resultsRes = await guardSection('results', 3, fetchResults);
    if (resultsRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(resultsRes.failureOrNull!);
    }
    final results = keepOr(
      'Results',
      resultsRes,
      previousSnapshot?.results,
      const <SemesterResult>[],
    );

    final marksRes = await guardSection('marks', 4, fetchMarks);
    if (marksRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(marksRes.failureOrNull!);
    }
    final marks = keepOr(
      'Marks',
      marksRes,
      previousSnapshot?.marks,
      const <SubjectMarks>[],
    );

    final timetableRes = await guardSection('timetable', 5, fetchTimetable);
    if (timetableRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(timetableRes.failureOrNull!);
    }
    final timetable = keepOr(
      'Timetable',
      timetableRes,
      previousSnapshot?.timetable,
      const <TimetableSlot>[],
    );

    final profileRes = await guardSection('profile', 6, fetchProfile);
    if (profileRes.isErr &&
        profileRes.failureOrNull!.code == PortalErrorCode.sessionExpired) {
      return PortalErr(profileRes.failureOrNull!);
    }
    var profile = profileRes.dataOrNull ?? previousSnapshot?.profile;
    if (profile == null) {
      // Allow completing sync cleanly when cached profile is absent but UID is known.
      if (results.isEmpty && attendance.isEmpty && timetable.isEmpty) {
        return PortalErr(profileRes.failureOrNull!);
      }
      profile = StudentProfile(uid: _lastUid, name: _lastUid);
      warnings.add('Profile unavailable (${profileRes.failureOrNull?.message ?? "error"})');
    } else if (profileRes.isErr) {
      warnings.add('Profile kept cached (${profileRes.failureOrNull!.message})');
    }

    // Never leave profile.semester blank/"0" when GetReport or Results know the semester.
    final semNum = int.tryParse(profile.semester.replaceAll(RegExp(r'[^\d]'), '')) ?? 0;
    if (semNum <= 0) {
      if (_inferredSemester.isNotEmpty) {
        profile = profile.copyWith(semester: _inferredSemester);
      } else if (results.isNotEmpty) {
        final maxSem = results
            .map((r) => int.tryParse(r.semester.replaceAll(RegExp(r'[^\d]'), '')) ?? 0)
            .fold<int>(0, (a, b) => a > b ? a : b);
        if (maxSem > 0) {
          profile = profile.copyWith(semester: '${maxSem + 1}');
        }
      }
    }

    final dateSheetRes = await guardSection('date sheet', 7, fetchDateSheet);
    if (dateSheetRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(dateSheetRes.failureOrNull!);
    }
    final dateSheet = keepOr(
      'Date sheet',
      dateSheetRes,
      previousSnapshot?.dateSheet,
      const <ExamScheduleEntry>[],
    );

    final coursesRes = await guardSection('courses', 8, fetchCourses);
    if (coursesRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(coursesRes.failureOrNull!);
    }
    final courses = keepOr(
      'Courses',
      coursesRes,
      previousSnapshot?.courses,
      const <CourseInfo>[],
    );

    final feesRes = await guardSection('fees', 9, fetchFeeStatements);
    if (feesRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(feesRes.failureOrNull!);
    }
    final fees = feesRes.isOk
        ? feesRes.dataOrNull
        : () {
            warnings.add(
              previousSnapshot?.feeSummary != null
                  ? 'Fees kept cached (${feesRes.failureOrNull?.message ?? "error"})'
                  : 'Fees unavailable (${feesRes.failureOrNull?.message ?? "error"})',
            );
            return previousSnapshot?.feeSummary;
          }();

    final hostelRes = await guardSection('hostel', 10, fetchHostelDetails);
    if (hostelRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(hostelRes.failureOrNull!);
    }
    final hostel = hostelRes.isOk
        ? hostelRes.dataOrNull
        : () {
            warnings.add(
              previousSnapshot?.hostel != null
                  ? 'Hostel kept cached (${hostelRes.failureOrNull?.message ?? "error"})'
                  : 'Hostel unavailable (${hostelRes.failureOrNull?.message ?? "error"})',
            );
            return previousSnapshot?.hostel;
          }();

    // Fast hostel leave history + MOOCs, then StudentHome WebMethods LAST.
    final leavesRes = await guardSection('leaves, MOOCs & notices', 11, fetchLeaves);
    final leaves = keepOr(
      'Leaves',
      leavesRes,
      previousSnapshot?.leaves,
      const <LeaveRecord>[],
    );
    final moocsRes = await fetchMoocCoordinators();
    final moocs = keepOr(
      'MOOCs',
      moocsRes,
      previousSnapshot?.moocCoordinators,
      const <MoocCoordinator>[],
    );
    final noticesRes = await fetchNotices();
    final notices = keepOr(
      'Notices',
      noticesRes,
      previousSnapshot?.notices,
      const <NoticeItem>[],
    );

    await debugCapture?.flushSummary();
    onProgress?.call('Done', total, total);
    return PortalOk(
      AcademicSnapshot(
        portalId: portalId,
        fetchedAt: DateTime.now(),
        profile: profile,
        attendance: attendance,
        lectures: previousSnapshot?.lectures ?? const [],
        timetable: timetable,
        marks: marks,
        results: results,
        dateSheet: dateSheet,
        courses: courses,
        feeSummary: fees,
        leaves: leaves,
        hostel: hostel,
        notices: notices,
        moocCoordinators: moocs,
        syncWarnings: warnings,
      ),
    );
  }

  /// Debug-only 12-step verification probe walking every CUIMS module under the
  /// sliding-window `AspxPageRateLimiter`, plus sampling `GetFullReport` on the
  /// first subject and capturing `marks_after_dropdown.html` if initial marks are empty.
  Future<
      PortalResult<
          ({
            AcademicSnapshot snapshot,
            int capturedCount,
            int totalCount,
          })>> runAllTabsProbe({
    AcademicSnapshot? previousSnapshot,
    SyncProgressCallback? onProgress,
    Future<bool> Function()? onSessionPoisoned,
  }) async {
    _recoveryAttemptedThisSync = false;
    var midRunRenewalUsed = false;
    const total = 12;
    var captured = 0;
    final warnings = <String>[];

    Future<PortalResult<T>> step<T>(
      String label,
      int index,
      Future<PortalResult<T>> Function() fn,
    ) async {
      onProgress?.call('Syncing $label ($index/$total)...', index - 1, total);
      try {
        var r = await fn();
        final hitPoison =
            (r.failureOrNull?.code == PortalErrorCode.portalDown && lastSessionPoisoned) ||
                r.failureOrNull?.code == PortalErrorCode.sessionExpired;
        if (hitPoison && !midRunRenewalUsed && onSessionPoisoned != null) {
          midRunRenewalUsed = true;
          onProgress?.call('Renewing session for $label ($index/$total)...', index - 1, total);
          final renewed = await onSessionPoisoned();
          if (renewed) {
            r = await fn();
          }
        }
        if (r.isOk) {
          captured++;
        } else {
          warnings.add('$label: ${r.failureOrNull?.message ?? "failed"}');
        }
        return r;
      } catch (e) {
        warnings.add('$label: $e');
        return PortalErr(
          PortalFailure(code: PortalErrorCode.parseError, message: '$e'),
        );
      }
    }

    // 1. Attendance + GetReport + GetFullReport sample on 1st subject
    final attRes = await step('attendance', 1, () async {
      final r = await fetchAttendance();
      if (r.isOk && r.dataOrNull!.isNotEmpty) {
        final first = r.dataOrNull!.first;
        if (first.encryptCode.isNotEmpty) {
          await fetchSubjectLectures(
            first,
            captureFile: 'attendance_fullreport_sample.json',
          );
        }
      }
      return r;
    });
    final attendance = attRes.dataOrNull ?? previousSnapshot?.attendance ?? const [];

    // 2. Timetable
    final ttRes = await step('timetable', 2, fetchTimetable);
    final timetable = ttRes.dataOrNull ?? previousSnapshot?.timetable ?? const [];

    // 3. Profile
    final profRes = await step('profile', 3, fetchProfile);
    var profile =
        profRes.dataOrNull ?? previousSnapshot?.profile ?? StudentProfile(uid: _lastUid, name: _lastUid);

    // 4. Results
    final resRes = await step('results', 4, fetchResults);
    final results = resRes.dataOrNull ?? previousSnapshot?.results ?? const [];

    final semNum = int.tryParse(profile.semester.replaceAll(RegExp(r'[^\d]'), '')) ?? 0;
    if (semNum <= 0) {
      if (_inferredSemester.isNotEmpty) {
        profile = profile.copyWith(semester: _inferredSemester);
      } else if (results.isNotEmpty) {
        final maxSem = results
            .map((r) => int.tryParse(r.semester.replaceAll(RegExp(r'[^\d]'), '')) ?? 0)
            .fold<int>(0, (a, b) => a > b ? a : b);
        if (maxSem > 0) profile = profile.copyWith(semester: '${maxSem + 1}');
      }
    }

    // 5. Marks (+ dropdown switch sample if empty)
    final marksRes = await step(
      'marks',
      5,
      () => fetchMarks(captureDropdownSample: true),
    );
    final marks = marksRes.dataOrNull ?? previousSnapshot?.marks ?? const [];

    // 6. Date Sheet
    final dsRes = await step('date sheet', 6, fetchDateSheet);
    final dateSheet = dsRes.dataOrNull ?? previousSnapshot?.dateSheet ?? const [];

    // 7. Courses
    final coursesRes = await step('courses', 7, fetchCourses);
    final courses = coursesRes.dataOrNull ?? previousSnapshot?.courses ?? const [];

    // 8. Fees (details + receipts)
    final feesRes = await step('fees', 8, fetchFeeStatements);
    final fees = feesRes.dataOrNull ?? previousSnapshot?.feeSummary;

    // 9. Hostel Details
    final hostelRes = await step('hostel', 9, fetchHostelDetails);
    final hostel = hostelRes.dataOrNull ?? previousSnapshot?.hostel;

    // 10. Hostel Leave
    final leaveRes = await step('hostel leave', 10, fetchLeaves);
    final leaves = leaveRes.dataOrNull ?? previousSnapshot?.leaves ?? const [];

    // 11. MOOCs
    final moocRes = await step('MOOCs', 11, fetchMoocCoordinators);
    final moocs = moocRes.dataOrNull ?? previousSnapshot?.moocCoordinators ?? const [];

    // 12. Notices (announcements + messages WebMethods)
    final noticesRes = await step('notices', 12, fetchNotices);
    final notices = noticesRes.dataOrNull ?? previousSnapshot?.notices ?? const [];

    await debugCapture?.flushSummary();
    onProgress?.call('Done ($captured/$total)', total, total);
    return PortalOk((
      snapshot: AcademicSnapshot(
        portalId: portalId,
        fetchedAt: DateTime.now(),
        profile: profile,
        attendance: attendance,
        lectures: previousSnapshot?.lectures ?? const [],
        timetable: timetable,
        marks: marks,
        results: results,
        dateSheet: dateSheet,
        courses: courses,
        feeSummary: fees,
        leaves: leaves,
        hostel: hostel,
        notices: notices,
        moocCoordinators: moocs,
        syncWarnings: warnings,
      ),
      capturedCount: captured,
      totalCount: total,
    ));
  }
}
