import 'package:html/dom.dart';
import 'package:html/parser.dart' as html_parser;

/// Helpers for stateful ASP.NET WebForms pages (__VIEWSTATE, postbacks, tables).
class WebFormsHelper {
  const WebFormsHelper._();

  static Document parseHtml(String rawHtml) => html_parser.parse(rawHtml);

  /// Extracts all hidden ASP.NET state fields required for a valid postback.
  static Map<String, String> extractHiddenFields(Document doc) {
    final fields = <String, String>{};
    for (final input in doc.querySelectorAll('input[type="hidden"]')) {
      final name = input.attributes['name'];
      if (name != null && name.isNotEmpty) {
        fields[name] = input.attributes['value'] ?? '';
      }
    }
    return fields;
  }

  static bool hasViewState(Document doc) {
    final el = doc.querySelector('input[name="__VIEWSTATE"]');
    return el != null && (el.attributes['value'] ?? '').isNotEmpty;
  }

  /// Checks whether an HTML response looks like a login/session-expired screen.
  static bool isLoginPage(String rawHtml, {Uri? finalUri}) {
    final path = finalUri?.path.toLowerCase() ?? '';
    if (path.contains('login.aspx') || path.endsWith('/default.aspx')) {
      return true;
    }
    final lower = rawHtml.toLowerCase();
    return lower.contains('txtuserid') ||
        lower.contains('txtloginpassword') ||
        lower.contains('btnlogin');
  }

  /// Checks whether a response landed on CUIMS `/error.html` or rendered its
  /// generic error page markup.
  static bool isErrorPage(String rawHtml, {Uri? finalUri}) {
    final path = finalUri?.path.toLowerCase() ?? '';
    if (path.endsWith('/error.html') || path == 'error.html') {
      return true;
    }
    final lower = rawHtml.toLowerCase();
    return lower.contains('<title>uims error</title>') ||
        lower.contains('whoops, something broke!');
  }

  /// Parses ASP.NET MicrosoftAjax UpdatePanel delta responses of the form
  /// `<length>|<type>|<id>|<content>|`.
  static List<({String type, String id, String content})> parseUpdatePanelDelta(
    String raw,
  ) {
    final parts = <({String type, String id, String content})>[];
    var idx = 0;
    while (idx < raw.length) {
      final lenEnd = raw.indexOf('|', idx);
      if (lenEnd <= idx) break;
      final len = int.tryParse(raw.substring(idx, lenEnd).trim());
      if (len == null || len < 0) break;

      final typeEnd = raw.indexOf('|', lenEnd + 1);
      if (typeEnd < 0) break;
      final type = raw.substring(lenEnd + 1, typeEnd);

      final idEnd = raw.indexOf('|', typeEnd + 1);
      if (idEnd < 0) break;
      final id = raw.substring(typeEnd + 1, idEnd);

      final contentStart = idEnd + 1;
      final contentEnd = contentStart + len;
      if (contentEnd > raw.length) break;
      final content = raw.substring(contentStart, contentEnd);
      parts.add((type: type, id: id, content: content));

      idx = contentEnd;
      if (idx < raw.length && raw[idx] == '|') idx++;
    }
    return parts;
  }

  /// Extracts updated hidden fields (`__VIEWSTATE`, etc.) from an UpdatePanel delta.
  static Map<String, String> extractDeltaHiddenFields(String raw) {
    final out = <String, String>{};
    for (final part in parseUpdatePanelDelta(raw)) {
      if (part.type == 'hiddenField') {
        out[part.id] = part.content;
      }
    }
    return out;
  }

  /// Extracts a URL-decoded `pageRedirect` target (e.g. `/error.html` or `/Login.aspx`)
  /// from an ASP.NET MicrosoftAjax UpdatePanel delta response, or `null` if none.
  static String? extractDeltaRedirect(String raw) {
    for (final part in parseUpdatePanelDelta(raw)) {
      if (part.type == 'pageRedirect' && part.content.isNotEmpty) {
        try {
          return Uri.decodeComponent(part.content);
        } catch (_) {
          return part.content;
        }
      }
    }
    return null;
  }

  /// Detects JPEG vs PNG image format from magic bytes; defaults to `'jpg'` if unknown.
  static String detectImageExtension(List<int> bytes) {
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      return 'png';
    }
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'jpg';
    }
    if (bytes.length >= 4 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46) {
      return 'gif';
    }
    return 'bin';
  }

  /// Builds a postback payload mimicking an ASP.NET __doPostBack trigger.
  static Map<String, String> buildPostback(
    Document doc, {
    required String eventTarget,
    String eventArgument = '',
    Map<String, String> overrides = const {},
  }) {
    final payload = extractHiddenFields(doc);
    payload['__EVENTTARGET'] = eventTarget;
    payload['__EVENTARGUMENT'] = eventArgument;
    payload.addAll(overrides);
    return payload;
  }

  /// Builds a full ASP.NET WebForms POST payload preserving hidden fields AND
  /// the currently selected `<option>` value of every named `<select>` inside
  /// the main `<form>`, avoiding `__EVENTVALIDATION` or lost-dropdown issues.
  static Map<String, String> buildFormStatePostback(
    Document doc, {
    String eventTarget = '',
    String eventArgument = '',
    Map<String, String> overrides = const {},
  }) {
    final payload = extractHiddenFields(doc);
    final root = doc.querySelector('form') ?? doc;
    for (final select in root.querySelectorAll('select[name]')) {
      final name = select.attributes['name']?.trim() ?? '';
      if (name.isEmpty) continue;
      final selected = select.querySelector('option[selected]') ??
          select.querySelector('option');
      if (selected != null) {
        payload[name] = selected.attributes['value'] ?? selected.text.trim();
      }
    }
    payload['__EVENTTARGET'] = eventTarget;
    payload['__EVENTARGUMENT'] = eventArgument;
    payload.addAll(overrides);
    return payload;
  }

  /// Encodes a form field map as `application/x-www-form-urlencoded`.
  static String encodeFormBody(Map<String, String> fields) => fields.entries
      .map(
        (e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
      )
      .join('&');

  /// Extracts `<option>` value -> label pairs for a `<select>` CSS selector.
  static Map<String, String> extractSelectOptions(
    Document doc,
    String selectSelector,
  ) {
    final result = <String, String>{};
    final select = doc.querySelector(selectSelector);
    if (select == null) return result;
    for (final opt in select.querySelectorAll('option')) {
      final value = opt.attributes['value']?.trim() ?? '';
      final text = opt.text.trim();
      if (value.isNotEmpty && text.isNotEmpty) {
        result[value] = text;
      }
    }
    return result;
  }

  /// Extracts normalized header -> cell rows from an HTML `<table>`.
  static List<List<String>> extractTableRows(
    Element? table, {
    bool skipHeader = true,
  }) {
    if (table == null) return const [];
    final rows = <List<String>>[];
    final trs = table.querySelectorAll('tr');
    for (var i = 0; i < trs.length; i++) {
      if (skipHeader && i == 0 && trs[i].querySelectorAll('th').isNotEmpty) {
        continue;
      }
      final cells = trs[i]
          .querySelectorAll('td, th')
          .map((c) => cleanText(c.text))
          .toList();
      if (cells.isNotEmpty && cells.any((c) => c.isNotEmpty)) {
        rows.add(cells);
      }
    }
    return rows;
  }

  static String cleanText(String s) =>
      s.replaceAll('\u00a0', ' ').replaceAll(RegExp(r'\s+'), ' ').trim();

  static String textBySelector(Document doc, String selector) =>
      cleanText(doc.querySelector(selector)?.text ?? '');
}
