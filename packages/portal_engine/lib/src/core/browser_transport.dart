import 'dart:typed_data';

class BrowserStep1Result {
  const BrowserStep1Result({
    required this.ok,
    this.captchaBytes,
    this.step2Url = '',
    this.html = '',
    this.errorCode,
    this.message,
  });

  final bool ok;
  final Uint8List? captchaBytes;
  final String step2Url;
  final String html;
  final String? errorCode;
  final String? message;
}

class BrowserStep2Result {
  const BrowserStep2Result({
    required this.ok,
    this.finalUrl = '',
    this.html = '',
    this.cookieHeader = '',
    this.captchaBytes,
    this.errorCode,
    this.message,
  });

  final bool ok;
  final String finalUrl;
  final String html;
  final String cookieHeader;
  final Uint8List? captchaBytes;
  final String? errorCode;
  final String? message;
}

class BrowserPageResult {
  const BrowserPageResult({
    required this.ok,
    this.finalUrl = '',
    this.html = '',
    this.cookieHeader = '',
    this.errorCode,
    this.message,
  });

  final bool ok;
  final String finalUrl;
  final String html;
  final String cookieHeader;
  final String? errorCode;
  final String? message;
}

class BrowserWebMethodResult {
  const BrowserWebMethodResult({
    required this.ok,
    this.statusCode = 0,
    this.body = '',
    this.finalUrl = '',
    this.errorCode,
    this.message,
  });

  final bool ok;
  final int statusCode;
  final String body;
  final String finalUrl;
  final String? errorCode;
  final String? message;
}

class BrowserBinaryResult {
  const BrowserBinaryResult({
    required this.ok,
    this.statusCode = 0,
    this.bytes,
    this.errorCode,
    this.message,
  });

  final bool ok;
  final int statusCode;
  final Uint8List? bytes;
  final String? errorCode;
  final String? message;
}

/// Pure-Dart abstraction over a native headless Chromium transport (e.g., Android
/// `android.webkit.WebView` via `MethodChannel` in `apps/mobile`). Keeps
/// `portal_engine` 100% pure Dart with zero Flutter/Android imports.
abstract interface class CuimsBrowserTransport {
  Future<BrowserStep1Result> startLoginStep1(String uid);
  Future<Uint8List?> reloadCaptcha();
  Future<BrowserStep2Result> submitLoginStep2({
    required String password,
    required String captchaText,
  });
  Future<BrowserPageResult> fetchPage(
    String path, {
    String? waitForSelector,
    int extraWaitMs = 0,
  });
  Future<BrowserWebMethodResult> postWebMethod(String path, String jsonBody);
  Future<BrowserWebMethodResult> postForm(String path, String formBody);
  Future<BrowserPageResult> selectDropdownAndWait({
    required String selectCss,
    required String optionValue,
    int waitMs = 2500,
  });
  Future<BrowserBinaryResult> fetchBinary(String path);
  Future<BrowserBinaryResult> downloadLecturePlanPdf({
    required String courseCode,
    String eventTarget = '',
    String eventArg = '',
  });
  Future<void> hydrateCookies(String cookieHeader);
  Future<String> getCookies();
  Future<void> clearSession();
}
