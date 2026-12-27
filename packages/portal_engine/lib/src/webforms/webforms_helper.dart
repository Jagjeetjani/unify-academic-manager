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
