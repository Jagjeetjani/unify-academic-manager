import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:portal_engine/portal_engine.dart';

/// Android native `android.webkit.WebView` implementation of [CuimsBrowserTransport]
/// over `MethodChannel('com.cupulse.academics/cuims_webview')`.
/// Zero Flutter WebView plugin dependencies; strict host pinning & SSL enforcement
/// happen natively inside `CuimsWebViewBridge.kt`.
class CuimsWebViewTransport implements CuimsBrowserTransport {
  CuimsWebViewTransport();

  static const MethodChannel _channel =
      MethodChannel('com.cupulse.academics/cuims_webview');

  Uint8List? _decodeB64(Object? raw) {
    final s = raw as String?;
    if (s == null || s.isEmpty) return null;
    try {
      return base64Decode(s);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<BrowserStep1Result> startLoginStep1(String uid) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      'startLoginStep1',
      {'uid': uid},
    );
    if (map == null) {
      return const BrowserStep1Result(
        ok: false,
        errorCode: 'networkError',
        message: 'Native WebView bridge returned empty response.',
      );
    }
    return BrowserStep1Result(
      ok: map['ok'] as bool? ?? false,
      captchaBytes: _decodeB64(map['captchaBase64']),
      step2Url: map['step2Url'] as String? ?? (map['finalUrl'] as String? ?? ''),
      html: map['html'] as String? ?? '',
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String?,
    );
  }

  @override
  Future<Uint8List?> reloadCaptcha() async {
    final map = await _channel.invokeMapMethod<String, dynamic>('reloadCaptcha');
    if (map == null || (map['ok'] as bool? ?? false) == false) return null;
    return _decodeB64(map['captchaBase64']);
  }

  @override
  Future<BrowserStep2Result> submitLoginStep2({
    required String password,
    required String captchaText,
  }) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      'submitLoginStep2',
      {'password': password, 'captchaText': captchaText},
    );
    if (map == null) {
      return const BrowserStep2Result(
        ok: false,
        errorCode: 'networkError',
        message: 'Native WebView login returned empty response.',
      );
    }
    return BrowserStep2Result(
      ok: map['ok'] as bool? ?? false,
      finalUrl: map['finalUrl'] as String? ?? '',
      html: map['html'] as String? ?? '',
      cookieHeader: map['cookieHeader'] as String? ?? '',
      captchaBytes: _decodeB64(map['captchaBase64']),
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String?,
    );
  }

  @override
  Future<BrowserPageResult> fetchPage(
    String path, {
    String? waitForSelector,
    int extraWaitMs = 0,
  }) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      'fetchPage',
      {
        'path': path,
        if (waitForSelector != null) 'waitForSelector': waitForSelector,
        'extraWaitMs': extraWaitMs,
      },
    );
    if (map == null) {
      return const BrowserPageResult(
        ok: false,
        errorCode: 'networkError',
        message: 'Native WebView page fetch returned empty response.',
      );
    }
    return BrowserPageResult(
      ok: map['ok'] as bool? ?? false,
      finalUrl: map['finalUrl'] as String? ?? '',
      html: map['html'] as String? ?? '',
      cookieHeader: map['cookieHeader'] as String? ?? '',
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String?,
    );
  }

  @override
  Future<BrowserWebMethodResult> postWebMethod(
    String path,
    String jsonBody,
  ) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      'postWebMethod',
      {'path': path, 'jsonBody': jsonBody},
    );
    if (map == null) {
      return const BrowserWebMethodResult(
        ok: false,
        errorCode: 'networkError',
        message: 'Native WebView WebMethod returned empty response.',
      );
    }
    return BrowserWebMethodResult(
      ok: map['ok'] as bool? ?? false,
      statusCode: (map['statusCode'] as num?)?.toInt() ?? 0,
      body: map['body'] as String? ?? '',
      finalUrl: map['finalUrl'] as String? ?? '',
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String?,
    );
  }

  @override
  Future<BrowserWebMethodResult> postForm(
    String path,
    String formBody,
  ) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      'postForm',
      {'path': path, 'formBody': formBody},
    );
    if (map == null) {
      return const BrowserWebMethodResult(
        ok: false,
        errorCode: 'networkError',
        message: 'Native WebView form POST returned empty response.',
      );
    }
    return BrowserWebMethodResult(
      ok: map['ok'] as bool? ?? false,
      statusCode: (map['statusCode'] as num?)?.toInt() ?? 0,
      body: map['body'] as String? ?? '',
      finalUrl: map['finalUrl'] as String? ?? '',
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String?,
    );
  }

  @override
  Future<BrowserPageResult> selectDropdownAndWait({
    required String selectCss,
    required String optionValue,
    int waitMs = 2500,
  }) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      'selectDropdownAndWait',
      {
        'selectCss': selectCss,
        'optionValue': optionValue,
        'waitMs': waitMs,
      },
    );
    if (map == null) {
      return const BrowserPageResult(
        ok: false,
        errorCode: 'networkError',
        message: 'Native WebView dropdown switch returned empty response.',
      );
    }
    return BrowserPageResult(
      ok: map['ok'] as bool? ?? false,
      finalUrl: map['finalUrl'] as String? ?? '',
      html: map['html'] as String? ?? '',
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String?,
    );
  }

  @override
  Future<BrowserBinaryResult> fetchBinary(String path) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      'fetchBinary',
      {'path': path},
    );
    if (map == null) {
      return const BrowserBinaryResult(
        ok: false,
        errorCode: 'networkError',
        message: 'Native WebView binary fetch returned empty response.',
      );
    }
    return BrowserBinaryResult(
      ok: map['ok'] as bool? ?? false,
      statusCode: (map['statusCode'] as num?)?.toInt() ?? 0,
      bytes: _decodeB64(map['base64']),
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String?,
    );
  }

  @override
  Future<BrowserBinaryResult> downloadLecturePlanPdf({
    required String courseCode,
    String eventTarget = '',
    String eventArg = '',
  }) async {
    final map = await _channel.invokeMapMethod<String, dynamic>(
      'downloadLecturePlanPdf',
      {
        'courseCode': courseCode,
        'eventTarget': eventTarget,
        'eventArg': eventArg,
      },
    );
    if (map == null) {
      return const BrowserBinaryResult(
        ok: false,
        errorCode: 'networkError',
        message: 'Native WebView PDF download returned empty response.',
      );
    }
    return BrowserBinaryResult(
      ok: map['ok'] as bool? ?? false,
      statusCode: (map['statusCode'] as num?)?.toInt() ?? 0,
      bytes: _decodeB64(map['base64']),
      errorCode: map['errorCode'] as String?,
      message: map['message'] as String?,
    );
  }

  @override
  Future<void> hydrateCookies(String cookieHeader) async {
    if (cookieHeader.trim().isEmpty) return;
    await _channel.invokeMethod<bool>(
      'hydrateCookies',
      {'cookieHeader': cookieHeader},
    );
  }

  @override
  Future<String> getCookies() async =>
      await _channel.invokeMethod<String>('getCookies') ?? '';

  @override
  Future<void> clearSession() async {
    await _channel.invokeMethod<bool>('clearSession');
  }
}
