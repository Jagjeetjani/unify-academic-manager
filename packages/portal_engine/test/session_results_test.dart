import 'dart:typed_data';
import 'package:portal_engine/portal_engine.dart';
import 'package:test/test.dart';

class _SessionFakeTransport implements CuimsBrowserTransport {
  final List<String> formBodies = [];
  int postFormCalls = 0;

  static const String seedFinalHtml = '''
  <html><body><form id="form1">
    <input type="hidden" name="__VIEWSTATE" value="VS1" />
    <input type="hidden" name="__EVENTVALIDATION" value="EV1" />
    <select name="ctl00\$ContentPlaceHolder1\$wucResult1\$ddlResultType" id="ContentPlaceHolder1_wucResult1_ddlResultType">
      <option selected="selected" value="Final">Final</option>
      <option value="Session">Session</option>
    </select>
    <input type="submit" name="ctl00\$ContentPlaceHolder1\$wucResult1\$btnShowResult" value="Show Result" id="ContentPlaceHolder1_wucResult1_btnShowResult" />
    <table id="ContentPlaceHolder1_wucResult1_dlResult">
      <tr><td>
        <div id="ContentPlaceHolder1_wucResult1_dlResult_div_sticky_0">
          <span id="ContentPlaceHolder1_wucResult1_dlResult_lblSem_0">2</span>
          <span>SGPA : 8.40</span>
        </div>
        <table id="ContentPlaceHolder1_wucResult1_dlResult_Repeater1_0">
          <tr><th>Subject Code</th><th>Subject Name</th><th>Credits</th><th>Grade</th></tr>
          <tr><td>25CSH-102</td><td>Data Structures</td><td>4.00</td><td>A</td></tr>
        </table>
      </td></tr>
    </table>
    <span id="ContentPlaceHolder1_wucResult1_lblCGPA">8.40</span>
  </form></body></html>
  ''';

  static const String afterTypeSessionHtml = '''
  <html><body><form id="form1">
    <input type="hidden" name="__VIEWSTATE" value="VS2" />
    <input type="hidden" name="__EVENTVALIDATION" value="EV2" />
    <select name="ctl00\$ContentPlaceHolder1\$wucResult1\$ddlResultType" id="ContentPlaceHolder1_wucResult1_ddlResultType">
      <option value="Final">Final</option>
      <option selected="selected" value="Session">Session</option>
    </select>
    <select name="ctl00\$ContentPlaceHolder1\$wucResult1\$ddlSession" id="ContentPlaceHolder1_wucResult1_ddlSession">
      <option selected="selected" value="0">--Select--</option>
      <option value="DEC2026">Dec-2026</option>
      <option value="MAY2026">May-2026</option>
      <option value="DEC2024">Dec-2024</option>
    </select>
    <select name="ctl00\$ContentPlaceHolder1\$wucResult1\$ddlCategory" id="ContentPlaceHolder1_wucResult1_ddlCategory">
      <option value="0">--Select--</option>
    </select>
    <input type="submit" name="ctl00\$ContentPlaceHolder1\$wucResult1\$btnShowResult" value="Show Result" id="ContentPlaceHolder1_wucResult1_btnShowResult" />
  </form></body></html>
  ''';

  static String afterSessionHtml(String sessionVal, List<String> cats) {
    final opts = cats
        .map((c) => '<option value="$c">$c</option>')
        .join('\n');
    return '''
    <html><body><form id="form1">
      <input type="hidden" name="__VIEWSTATE" value="VS_$sessionVal" />
      <select name="ctl00\$ContentPlaceHolder1\$wucResult1\$ddlResultType" id="ContentPlaceHolder1_wucResult1_ddlResultType">
        <option value="Final">Final</option>
        <option selected="selected" value="Session">Session</option>
      </select>
      <select name="ctl00\$ContentPlaceHolder1\$wucResult1\$ddlSession" id="ContentPlaceHolder1_wucResult1_ddlSession">
        <option value="DEC2026"${sessionVal == 'DEC2026' ? ' selected="selected"' : ''}>Dec-2026</option>
        <option value="MAY2026"${sessionVal == 'MAY2026' ? ' selected="selected"' : ''}>May-2026</option>
        <option value="DEC2024">Dec-2024</option>
      </select>
      <select name="ctl00\$ContentPlaceHolder1\$wucResult1\$ddlCategory" id="ContentPlaceHolder1_wucResult1_ddlCategory">
        $opts
      </select>
      <input type="submit" name="ctl00\$ContentPlaceHolder1\$wucResult1\$btnShowResult" value="Show Result" id="ContentPlaceHolder1_wucResult1_btnShowResult" />
    </form></body></html>
    ''';
  }

  static const String dec2026RegularHtml = '''
  <html><body><form id="form1">
    <input type="hidden" name="__VIEWSTATE" value="VS_SHOW1" />
    <select name="ctl00\$ContentPlaceHolder1\$wucResult1\$ddlResultType" id="ContentPlaceHolder1_wucResult1_ddlResultType">
      <option selected="selected" value="Session">Session</option>
    </select>
    <select name="ctl00\$ContentPlaceHolder1\$wucResult1\$ddlSession" id="ContentPlaceHolder1_wucResult1_ddlSession">
      <option selected="selected" value="DEC2026">Dec-2026</option>
      <option value="MAY2026">May-2026</option>
      <option value="DEC2024">Dec-2024</option>
    </select>
    <select name="ctl00\$ContentPlaceHolder1\$wucResult1\$ddlCategory" id="ContentPlaceHolder1_wucResult1_ddlCategory">
      <option selected="selected" value="Regular">Regular</option>
      <option value="Reappear">Reappear</option>
    </select>
    <input type="submit" name="ctl00\$ContentPlaceHolder1\$wucResult1\$btnShowResult" value="Show Result" id="ContentPlaceHolder1_wucResult1_btnShowResult" />
    <table id="ContentPlaceHolder1_wucResult1_dlResult">
      <tr><td>
        <div id="ContentPlaceHolder1_wucResult1_dlResult_div_sticky_0">
          <span id="ContentPlaceHolder1_wucResult1_dlResult_lblSem_0">3</span>
          <span> SGPA : </span>
        </div>
        <table id="ContentPlaceHolder1_wucResult1_dlResult_Repeater1_0">
          <tr>
            <th>Subject Code</th>
            <th>Subject Name</th>
            <th>Internal Marks</th>
            <th>External Marks</th>
            <th>Credits</th>
            <th>Grade</th>
          </tr>
          <tr>
            <td>25CSH-201</td>
            <td>Algorithms</td>
            <td>71.43</td>
            <td>19.58</td>
            <td>4.00</td>
            <td>A+</td>
          </tr>
          <tr>
            <td>25CSH-202</td>
            <td>Operating Systems</td>
            <td>60.00</td>
            <td>18.00</td>
            <td>4.00</td>
            <td>A</td>
          </tr>
          <tr>
            <td>25UCH-209</td>
            <td>Community Service</td>
            <td>-</td>
            <td>-</td>
            <td>0.00</td>
            <td>Qualified</td>
          </tr>
        </table>
      </td></tr>
    </table>
  </form></body></html>
  ''';

  @override
  Future<BrowserWebMethodResult> postForm(String path, String formBody) async {
    postFormCalls++;
    formBodies.add(formBody);
    final params = Uri.splitQueryString(formBody);
    final eventTarget = params['__EVENTTARGET'] ?? '';
    final sess = params[r'ctl00$ContentPlaceHolder1$wucResult1$ddlSession'] ?? '';
    final cat = params[r'ctl00$ContentPlaceHolder1$wucResult1$ddlCategory'] ?? '';
    final isShow = params.containsKey(r'ctl00$ContentPlaceHolder1$wucResult1$btnShowResult');

    String html;
    if (eventTarget.contains('ddlResultType')) {
      html = afterTypeSessionHtml;
    } else if (eventTarget.contains('ddlSession')) {
      html = sess == 'DEC2026'
          ? afterSessionHtml('DEC2026', ['Regular', 'Reappear'])
          : afterSessionHtml('MAY2026', ['Regular']);
    } else if (isShow && sess == 'DEC2026' && cat == 'Regular') {
      html = dec2026RegularHtml;
    } else {
      html = afterSessionHtml(sess.isEmpty ? 'MAY2026' : sess, ['Regular'])
          .replaceFirst('</body>', '<p>No Record Found</p></body>');
    }

    return BrowserWebMethodResult(
      ok: true,
      statusCode: 200,
      body: html,
      finalUrl: 'https://students.cuchd.in/result.aspx',
    );
  }

  @override
  Future<BrowserStep1Result> startLoginStep1(String uid) async =>
      const BrowserStep1Result(ok: false);

  @override
  Future<Uint8List?> reloadCaptcha() async => null;

  @override
  Future<BrowserStep2Result> submitLoginStep2({
    required String password,
    required String captchaText,
  }) async =>
      const BrowserStep2Result(ok: false);

  @override
  Future<BrowserPageResult> fetchPage(
    String path, {
    String? waitForSelector,
    int extraWaitMs = 0,
  }) async =>
      const BrowserPageResult(
        ok: true,
        finalUrl: 'https://students.cuchd.in/result.aspx',
        html: seedFinalHtml,
      );

  @override
  Future<BrowserWebMethodResult> postWebMethod(String path, String jsonBody) async =>
      const BrowserWebMethodResult(ok: false);

  @override
  Future<BrowserPageResult> selectDropdownAndWait({
    required String selectCss,
    required String optionValue,
    int waitMs = 2500,
  }) async =>
      const BrowserPageResult(ok: false);

  @override
  Future<BrowserBinaryResult> fetchBinary(String path) async =>
      const BrowserBinaryResult(ok: false);

  @override
  Future<BrowserBinaryResult> downloadLecturePlanPdf({
    required String courseCode,
    String eventTarget = '',
    String eventArg = '',
  }) async =>
      const BrowserBinaryResult(ok: false);

  @override
  Future<void> hydrateCookies(String cookieHeader) async {}

  @override
  Future<String> getCookies() async => '';

  @override
  Future<void> clearSession() async {}
}

void main() {
  group('ResultGradeCalculator', () {
    test('computes weighted Est. SGPA skipping Qualified, S, and 0-credit rows', () {
      const subjects = [
        SubjectGrade(subjectCode: 'C1', subjectName: 'DSA', credits: 4, grade: 'A+'), // 40
        SubjectGrade(subjectCode: 'C2', subjectName: 'OS', credits: 4, grade: 'A'), // 36
        SubjectGrade(subjectCode: 'C3', subjectName: 'DBMS', credits: 3, grade: 'B+'), // 24
        SubjectGrade(subjectCode: 'C4', subjectName: 'CN', credits: 3, grade: 'B'), // 21
        SubjectGrade(subjectCode: 'C5', subjectName: 'EVS', credits: 2, grade: 'C+'), // 12
        SubjectGrade(subjectCode: 'C6', subjectName: 'Ethics', credits: 2, grade: 'C'), // 10
        SubjectGrade(subjectCode: 'C7', subjectName: 'Soft Skills', credits: 1, grade: 'D'), // 4
        SubjectGrade(subjectCode: 'C8', subjectName: 'Elective', credits: 1, grade: 'F'), // 0
        SubjectGrade(subjectCode: 'C9', subjectName: 'MOOC', credits: 1, grade: 'E'), // 0
        SubjectGrade(subjectCode: 'Q1', subjectName: 'NSS', credits: 0, grade: 'Qualified'),
        SubjectGrade(subjectCode: 'Q2', subjectName: 'Yoga', credits: 2, grade: 'Qualified'),
        SubjectGrade(subjectCode: 'Q3', subjectName: 'Seminar', credits: 2, grade: 'S'),
      ];
      // Weighted: 40+36+24+21+12+10+4+0+0 = 147; Credits: 4+4+3+3+2+2+1+1+1 = 21 => 7.00
      expect(ResultGradeCalculator.estimateSgpa(subjects), equals(7.0));
      expect(ResultGradeCalculator.pointsForGrade('Qualified'), isNull);
      expect(ResultGradeCalculator.pointsForGrade('S'), isNull);
      expect(ResultGradeCalculator.pointsForGrade('A+'), equals(10.0));
      expect(ResultGradeCalculator.pointsForGrade('E'), equals(0.0));
    });

    test('returns null when no GPA-bearing credits exist', () {
      const subjects = [
        SubjectGrade(subjectCode: 'Q1', subjectName: 'NSS', credits: 0, grade: 'Qualified'),
        SubjectGrade(subjectCode: 'Q2', subjectName: 'Sports', credits: 1, grade: 'S'),
      ];
      expect(ResultGradeCalculator.estimateSgpa(subjects), isNull);
    });

    test('filters sessions by UID admission year and falls back to latest 4', () {
      final rawOptions = {
        '0': '--Select--',
        'MAY2022': 'May-2022',
        'DEC2023': 'Dec-2023',
        'MAY2024': 'May-2024',
        'DEC2024': 'Dec-2024',
        'MAY2025': 'May-2025',
        'DEC2025': 'Dec-2025',
        'MAY2026': 'May-2026',
        'DEC2026': 'Dec-2026',
        'DEC2026I': 'Dec-2026(I)',
      };

      expect(ResultGradeCalculator.extractAdmissionYear('25BCS12345'), equals(2025));
      expect(ResultGradeCalculator.extractAdmissionYear('STUDENT'), isNull);

      final relevant25 = ResultGradeCalculator.filterRelevantSessionEntries(
        rawOptions,
        uid: '25BCS12345',
      );
      expect(
        relevant25.map((e) => e.value).toList(),
        equals(['Dec-2026', 'Dec-2026(I)', 'May-2026', 'Dec-2025', 'May-2025']),
      );

      final fallback = ResultGradeCalculator.filterRelevantSessionEntries(
        rawOptions,
        uid: 'LEGACYUSER',
      );
      expect(fallback.length, equals(4));
      expect(fallback.first.value, equals('Dec-2026'));

      final inc = ResultGradeCalculator.selectTargetSessions(
        rawOptions,
        uid: '25BCS12345',
        fullScan: false,
        cachedSessionLabels: {'May-2026', 'Dec-2025'},
      );
      expect(
        inc.map((e) => e.value).toList(),
        equals(['Dec-2026', 'Dec-2026(I)', 'May-2025']),
      );
    });
  });

  group('CuimsParsers.parseSessionResults', () {
    test('parses Int/Ext marks, blank SGPA, and computes Est. SGPA', () {
      final parsers = CuimsParsers(PortalBundle.cuimsDefault());
      final entries = parsers.parseSessionResults(
        _SessionFakeTransport.dec2026RegularHtml,
        session: 'Dec-2026',
        category: 'Regular',
        fetchedAt: DateTime(2026, 12, 31),
      );
      expect(entries, hasLength(1));
      final entry = entries.first;
      expect(entry.session, equals('Dec-2026'));
      expect(entry.category, equals('Regular'));
      expect(entry.semester, equals('Sem 3'));
      expect(entry.sgpa, isNull);
      expect(entry.estimatedSgpa, equals(9.5)); // (4*10 + 4*9) / 8 = 9.5
      expect(entry.subjects, hasLength(3));
      expect(entry.subjects[0].internalMarks, equals(71.43));
      expect(entry.subjects[0].externalMarks, equals(19.58));
      expect(entry.subjects[2].internalMarks, isNull);
      expect(entry.subjects[2].externalMarks, isNull);
    });

    test('returns empty list gracefully on No Record Found HTML', () {
      final parsers = CuimsParsers(PortalBundle.cuimsDefault());
      final entries = parsers.parseSessionResults(
        '<html><body><div>No Record Found</div></body></html>',
        session: 'May-2026',
        category: 'Reappear',
      );
      expect(entries, isEmpty);
    });

    test('rejects stale Regular - Dec-2026 banner when Aug-2026 / ReappearGoldenChance requested', () {
      final parsers = CuimsParsers(PortalBundle.cuimsDefault());
      final staleHtml = _SessionFakeTransport.dec2026RegularHtml.replaceFirst(
        '<table id="ContentPlaceHolder1_wucResult1_dlResult">',
        '<span id="ContentPlaceHolder1_wucResult1_lblResult">Regular - Dec-2026</span>'
        '<table id="ContentPlaceHolder1_wucResult1_dlResult">',
      );
      final rejected = parsers.parseSessionResults(
        staleHtml,
        session: 'Aug-2026',
        category: 'ReappearGoldenChance',
      );
      expect(rejected, isEmpty);

      final accepted = parsers.parseSessionResults(
        staleHtml,
        session: 'Dec-2026',
        category: 'Regular',
      );
      expect(accepted, hasLength(1));

      final finalBannerHtml = _SessionFakeTransport.dec2026RegularHtml.replaceFirst(
        '<table id="ContentPlaceHolder1_wucResult1_dlResult">',
        '<span id="ContentPlaceHolder1_wucResult1_lblResult">Student\'s Final Result</span>'
        '<table id="ContentPlaceHolder1_wucResult1_dlResult">',
      );
      expect(
        parsers.parseSessionResults(
          finalBannerHtml,
          session: 'Dec-2026',
          category: 'Regular',
        ),
        isEmpty,
      );
    });

    test('rejects JS alert("No Record Found") even when stale table remains in DOM', () {
      final parsers = CuimsParsers(PortalBundle.cuimsDefault());
      final alertHtml = _SessionFakeTransport.dec2026RegularHtml.replaceFirst(
        '</body>',
        "<script>alert('No Record Found');</script></body>",
      );
      expect(
        parsers.parseSessionResults(
          alertHtml,
          session: 'Dec-2026',
          category: 'Regular',
        ),
        isEmpty,
      );
    });
  });

  group('CuimsMohaliAdapter.fetchSessionResults', () {
    test('skips stale duplicate table fingerprint echoed across categories', () async {
      final transport = _EchoingFakeTransport();
      final fastBundle = PortalBundle.fromJson({
        'portalId': 'cuims_mohali',
        'baseUrl': 'https://students.cuchd.in',
        'pacing': {
          'minDelayMs': 0,
          'jitterMs': 0,
          'pageMinDelayMs': 0,
          'pageJitterMs': 0,
          'timeoutSeconds': 10,
          'maxRetries': 0,
        },
      });
      final adapter = CuimsMohaliAdapter(
        bundle: fastBundle,
        browserTransport: transport,
      );
      final res = await adapter.fetchSessionResults(
        uid: '25BCS99999',
        fullScan: true,
        initialResultsHtml: _SessionFakeTransport.seedFinalHtml,
      );
      expect(res.isOk, isTrue);
      final entries = res.dataOrNull!;
      expect(entries, hasLength(1));
      expect(entries.first.category, equals('Regular'));
      expect(entries.first.session, equals('Dec-2026'));
    });

    test('switches Result Type, filters older years, discovers categories, skips empty', () async {
      final transport = _SessionFakeTransport();
      final fastBundle = PortalBundle.fromJson({
        'portalId': 'cuims_mohali',
        'baseUrl': 'https://students.cuchd.in',
        'pacing': {
          'minDelayMs': 0,
          'jitterMs': 0,
          'pageMinDelayMs': 0,
          'pageJitterMs': 0,
          'timeoutSeconds': 10,
          'maxRetries': 0,
        },
      });
      final adapter = CuimsMohaliAdapter(
        bundle: fastBundle,
        browserTransport: transport,
      );

      final res = await adapter.fetchSessionResults(
        uid: '25BCS99999',
        fullScan: true,
        initialResultsHtml: _SessionFakeTransport.seedFinalHtml,
      );
      expect(res.isOk, isTrue);
      final entries = res.dataOrNull!;
      expect(entries, hasLength(1));
      expect(entries.first.session, equals('Dec-2026'));
      expect(entries.first.category, equals('Regular'));
      expect(entries.first.estimatedSgpa, equals(9.5));
      // DEC2024 must never be requested for a 25BCS student.
      expect(
        transport.formBodies.any((b) => b.contains('DEC2024')),
        isFalse,
      );
      // Both Regular and Reappear categories discovered dynamically for DEC2026.
      expect(
        transport.formBodies.any((b) => b.contains('ddlCategory=Reappear')),
        isTrue,
      );
    });
  });
}

class _EchoingFakeTransport extends _SessionFakeTransport {
  @override
  Future<BrowserWebMethodResult> postForm(String path, String formBody) async {
    final params = Uri.splitQueryString(formBody);
    final eventTarget = params['__EVENTTARGET'] ?? '';
    final sess = params[r'ctl00$ContentPlaceHolder1$wucResult1$ddlSession'] ?? '';
    final isShow =
        params.containsKey(r'ctl00$ContentPlaceHolder1$wucResult1$btnShowResult');

    String html;
    if (eventTarget.contains('ddlResultType')) {
      html = _SessionFakeTransport.afterTypeSessionHtml;
    } else if (eventTarget.contains('ddlSession')) {
      html = sess == 'DEC2026'
          ? _SessionFakeTransport.afterSessionHtml(
              'DEC2026',
              ['Regular', 'ReappearGoldenChance'],
            )
          : _SessionFakeTransport.afterSessionHtml('MAY2026', ['Summer']);
    } else if (isShow) {
      // Echo the exact same table with NO banner to verify previous-table fingerprint guard.
      html = _SessionFakeTransport.dec2026RegularHtml;
    } else {
      html = _SessionFakeTransport.afterSessionHtml('DEC2026', ['Regular']);
    }
    return BrowserWebMethodResult(
      ok: true,
      statusCode: 200,
      body: html,
      finalUrl: 'https://students.cuchd.in/result.aspx',
    );
  }
}
