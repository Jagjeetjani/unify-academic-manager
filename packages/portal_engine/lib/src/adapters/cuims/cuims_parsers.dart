import 'dart:convert';
import 'dart:typed_data';
import 'package:html/dom.dart';
import '../../core/portal_bundle.dart';
import '../../domain/result_grade_calculator.dart';
import '../../models/academic_models.dart';
import '../../webforms/webforms_helper.dart';

/// Declarative selector-driven HTML & WebMethod JSON parsers for CUIMS Mohali (`students.cuchd.in`).
/// Every CSS selector is read from [PortalBundle] so DOM updates can be patched remotely.
/// Validates that [bytes] is a real PDF payload (`%PDF-` magic header and > 100 bytes).
bool isValidPdfBytes(Uint8List bytes) =>
    bytes.length > 100 &&
    bytes[0] == 0x25 && // %
    bytes[1] == 0x50 && // P
    bytes[2] == 0x44 && // D
    bytes[3] == 0x46 && // F
    bytes[4] == 0x2D; // -

/// Normalizes a CUIMS course code for resilient cross-page matching
/// (strips whitespace, hyphens, and trailing `(T)`/`(P)`/`(L)`/`-T`/`-P` suffixes).
String normalizeCourseCode(String raw) {
  var s = raw.trim().toUpperCase();
  s = s.replaceFirst(RegExp(r'\s*\((?:T|P|L|PR|TH)\)\s*$'), '');
  s = s.replaceFirst(RegExp(r'[-\s]+(?:T|P|L)$'), '');
  return s.replaceAll(RegExp(r'[\s\-]+'), '');
}

/// Extracts `eventTarget`, `eventArg`, and optional `code` from a
/// `cuims://lecture-plan?...` URI (supports legacy bare `'cuims://lecture-plan'`).
({String eventTarget, String eventArg, String courseCode}) parseLecturePlanUri(
  String rawUrl, {
  String fallbackCode = '',
}) {
  final uri = Uri.tryParse(rawUrl.trim());
  if (uri == null || uri.scheme != 'cuims' || uri.host != 'lecture-plan') {
    return (eventTarget: '', eventArg: '', courseCode: fallbackCode.trim());
  }
  return (
    eventTarget: uri.queryParameters['eventTarget']?.trim() ?? '',
    eventArg: uri.queryParameters['eventArg']?.trim() ?? '',
    courseCode: (uri.queryParameters['code']?.trim().isNotEmpty == true)
        ? uri.queryParameters['code']!.trim()
        : fallbackCode.trim(),
  );
}

class CuimsParsers {
  const CuimsParsers(this.bundle);

  final PortalBundle bundle;

  StudentProfile parseProfile(String rawHtml, {String fallbackUid = ''}) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final kv = _extractKeyValuePairs(doc);

    String pick(String selKey, String defaultSel, List<String> mapKeys) {
      final fromSel = WebFormsHelper.textBySelector(
        doc,
        bundle.selector(selKey, defaultSel),
      );
      if (fromSel.isNotEmpty) return fromSel;
      for (final k in mapKeys) {
        final v = kv[k.toLowerCase()];
        if (v != null && v.isNotEmpty) return v;
      }
      return '';
    }

    // Contacts GridView (`gvStudentContacts`): prefer row where Contact Type is "Student".
    var contactPhone = '';
    var contactEmail = '';
    final contactsTable = doc.querySelector(
      bundle.selector('contactsGrid', '#ContentPlaceHolder1_gvStudentContacts'),
    );
    if (contactsTable != null) {
      final rows = contactsTable.querySelectorAll('tr').skip(1).toList();
      Element? preferred;
      for (final tr in rows) {
        final typeTxt = WebFormsHelper.cleanText(
          tr.querySelector('[id*="lblContactType"]')?.text ??
              (tr.querySelectorAll('td').isNotEmpty
                  ? tr.querySelectorAll('td').first.text
                  : ''),
        ).toLowerCase();
        if (typeTxt.contains('student')) {
          preferred = tr;
          break;
        }
        preferred ??= tr;
      }
      if (preferred != null) {
        contactPhone = WebFormsHelper.cleanText(
          preferred.querySelector('[id*="lblMobile"]')?.text ?? '',
        );
        contactEmail = WebFormsHelper.cleanText(
          preferred.querySelector('[id*="lblemailid"]')?.text ?? '',
        );
        if (contactPhone.isEmpty || contactEmail.isEmpty) {
          final cells = preferred.querySelectorAll('td');
          if (cells.length >= 5) {
            if (contactPhone.isEmpty) {
              contactPhone = WebFormsHelper.cleanText(cells[3].text);
            }
            if (contactEmail.isEmpty) {
              contactEmail = WebFormsHelper.cleanText(cells[4].text);
            }
          }
        }
      }
    }

    // Mentor GridView (`gvStudentMentor`) with legacy div fallback.
    var mentorName = '';
    var mentorCabin = '';
    var mentorEmail = '';
    var mentorPhone = '';
    final mentorTable = doc.querySelector(
      bundle.selector('mentorGrid', '#ContentPlaceHolder1_gvStudentMentor'),
    );
    if (mentorTable != null) {
      mentorName = WebFormsHelper.cleanText(
        mentorTable.querySelector('[id*="lblMentorName"]')?.text ?? '',
      );
      final mentorId = WebFormsHelper.cleanText(
        mentorTable.querySelector('[id*="lblMentorId"]')?.text ?? '',
      );
      final dept = WebFormsHelper.cleanText(
        mentorTable.querySelector('[id*="lblMentorDepartment"]')?.text ?? '',
      );
      final desig = WebFormsHelper.cleanText(
        mentorTable.querySelector('[id*="lblMentorDesignation"]')?.text ?? '',
      );
      final parts = [
        if (desig.isNotEmpty) desig,
        if (dept.isNotEmpty) dept,
        if (mentorId.isNotEmpty) 'ID: $mentorId',
      ];
      mentorCabin = parts.join(' • ');
      if (mentorName.isEmpty) {
        final rows = WebFormsHelper.extractTableRows(mentorTable);
        if (rows.isNotEmpty && rows.first.isNotEmpty) {
          mentorName = rows.first[0];
          if (rows.first.length >= 4) {
            mentorCabin = [rows.first[3], rows.first[2], 'ID: ${rows.first[1]}']
                .where((s) => s.isNotEmpty && s != 'ID: ')
                .join(' • ');
          }
        }
      }
    }

    if (mentorName.isEmpty) {
      mentorName = pick(
        'facultyAdvisorLabel',
        '#ctl00_ContentPlaceHolder1_lblFacultyAdvname',
        ['mentor', 'faculty advisor', 'mentor name'],
      );
    }

    final mentorBlock = doc.querySelector(
      bundle.selector('mentorBlock', '#ContentPlaceHolder1_divStudentMentorDetails'),
    );
    if (mentorBlock != null) {
      final mentorText = WebFormsHelper.cleanText(mentorBlock.text);
      mentorEmail = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}')
              .firstMatch(mentorText)
              ?.group(0) ??
          '';
      mentorPhone = RegExp(r'\b[6-9]\d{9}\b').firstMatch(mentorText)?.group(0) ?? '';
    }

    final img = doc.querySelector(
      bundle.selector('profileImage', '#ContentPlaceHolder1_imgStu'),
    );
    final rawSrc = img?.attributes['src']?.trim() ?? '';
    final photoUrl = rawSrc.isEmpty
        ? ''
        : (rawSrc.startsWith('http')
            ? rawSrc
            : (rawSrc.startsWith('data:')
                ? ''
                : Uri.parse(bundle.baseUrl).resolve(rawSrc).toString()));
    final photoBase64 = rawSrc.startsWith('data:image') && rawSrc.contains(',')
        ? rawSrc.split(',').last.trim()
        : '';

    final parsedUid = pick('studentUidLabel', '#ContentPlaceHolder1_lblUID', [
      'uid',
      'student id',
      'user id',
    ]);
    final program = pick(
      'studentProgramLabel',
      '#ContentPlaceHolder1_lblProgramCode',
      ['program code', 'program', 'degree', 'course'],
    );
    final dob = pick('studentDobLabel', '#ContentPlaceHolder1_lblDob', [
      'd.o.b.',
      'd.o.b',
      'date of birth',
      'dob',
    ]);
    final blood = pick(
      'studentBloodGroupLabel',
      '#ContentPlaceHolder1_lblBloodGroup',
      ['blood group'],
    );
    final address = pick(
      'studentAddressLabel',
      '#ContentPlaceHolder1_lblAddress',
      ['address', 'permanent address'],
    );
    final admissionYear = pick(
      'studentAdmissionYearLabel',
      '#ContentPlaceHolder1_lblAdmissionYear',
      ['admission year', 'batch', 'session'],
    );

    return StudentProfile(
      uid: parsedUid.isNotEmpty ? parsedUid : fallbackUid,
      name: pick('studentNameLabel', '#ContentPlaceHolder1_lblName', [
        'name',
        'student name',
      ]),
      rollNo: pick('studentRollNoLabel', '#ContentPlaceHolder1_lblRollNo', [
        'roll no',
        'roll no.',
        'university roll no',
      ]),
      registrationNo: pick(
        'studentRegNoLabel',
        '#ContentPlaceHolder1_lblRegNo',
        ['reg no', 'registration no', 'registration no.'],
      ),
      program: program,
      branch: pick('studentBranchLabel', '#ContentPlaceHolder1_lblBranch', [
        'branch',
        'department',
        'specialization',
      ]),
      section: pick(
        'studentSectionLabel',
        '#ContentPlaceHolder1_lblCurrentSection',
        ['current section', 'section'],
      ),
      semester: pick(
        'studentSemesterLabel',
        '#ContentPlaceHolder1_lblCurrentSemester',
        ['current semester', 'semester'],
      ),
      batch: admissionYear,
      email: contactEmail.isNotEmpty
          ? contactEmail
          : (kv['email id'] ?? kv['email'] ?? kv['university email'] ?? ''),
      phone: contactPhone.isNotEmpty
          ? contactPhone
          : (kv['mobile no.'] ?? kv['mobile no'] ?? kv['contact no'] ?? ''),
      dateOfBirth: dob,
      bloodGroup: blood,
      address: address,
      mentorName: mentorName,
      mentorEmail: mentorEmail,
      mentorPhone: mentorPhone,
      mentorCabin: mentorCabin,
      photoUrl: photoUrl,
      photoBase64: photoBase64,
    );
  }

  /// Extracts `(encryptedUid, sessionCode)` embedded by CUIMS inside
  /// `frmStudentCourseWiseAttendanceSummary.aspx` (`setTimeout(function () {getReport("<ENC_UID>",'26272');}, 200);`).
  ({String encryptedUid, String sessionCode})? extractAttendanceReportParams(
    String rawHtml,
  ) {
    final callMatch = RegExp(
      r'''getReport\s*\(\s*['"]([^'"]+)['"]\s*,\s*['"]([^'"]*)['"]\s*\)''',
      caseSensitive: false,
    ).firstMatch(rawHtml);
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final sesHidden = doc
            .querySelector(bundle.selector('attendanceHiddenSession', '#hfdbSelSes'))
            ?.attributes['value']
            ?.trim() ??
        '';
    final sesDropdown = doc
            .querySelector(bundle.selector('attendanceSessionDropdown', '#ddlSession'))
            ?.querySelector('option[selected]')
            ?.attributes['value']
            ?.trim() ??
        doc
            .querySelector(bundle.selector('attendanceSessionDropdown', '#ddlSession'))
            ?.querySelector('option')
            ?.attributes['value']
            ?.trim() ??
        '';
    final domSession = sesHidden.isNotEmpty ? sesHidden : sesDropdown;

    if (callMatch != null) {
      final encUid = callMatch.group(1)?.trim() ?? '';
      final callSession = callMatch.group(2)?.trim() ?? '';
      final session = callSession.isNotEmpty ? callSession : domSession;
      if (encUid.isNotEmpty && session.isNotEmpty) {
        return (encryptedUid: encUid, sessionCode: session);
      }
    }

    // Legacy fallback patterns
    final uidMatch = RegExp(
          r'''GetReport[\s\S]{0,200}?UID['"]?\s*[:=]\s*['"]([^'"]+)['"]''',
          caseSensitive: false,
        ).firstMatch(rawHtml) ??
        RegExp(
          r'''(?:hdnUid|hfUID|hfuid|txtUID)['"][^>]*value=['"]([^'"]+)['"]''',
          caseSensitive: false,
        ).firstMatch(rawHtml) ??
        RegExp(
          r'''var\s+(?:uid|UID|encUid)\s*=\s*['"]([^'"]+)['"]''',
        ).firstMatch(rawHtml);
    final encUid = uidMatch?.group(1)?.trim() ?? '';
    if (encUid.isNotEmpty && domSession.isNotEmpty) {
      return (encryptedUid: encUid, sessionCode: domSession);
    }
    return null;
  }

  /// Parses `POST /StudentHome.aspx/DisplaySubjectDetails` JSON response into
  /// fallback attendance entries plus optional semester label.
  ({List<SubjectAttendance> subjects, String semester})
      parseSubjectDetailsWebMethod(String webMethodResponseBody) {
    final decoded = jsonDecode(webMethodResponseBody);
    final rawD = decoded is Map<String, dynamic>
        ? (decoded['d']?.toString() ?? '')
        : '';
    if (rawD.isEmpty) return (subjects: const [], semester: '');
    final doc = WebFormsHelper.parseHtml(rawD);
    if (doc.querySelector('[id*="empty_subjects"]') != null &&
        rawD.toLowerCase().contains('no subject registered')) {
      return (subjects: const [], semester: '');
    }
    for (final noisy in doc.querySelectorAll('style, script, noscript')) {
      noisy.remove();
    }
    final subjects = <SubjectAttendance>[];
    var detectedSemester = '';
    for (final tr in doc.querySelectorAll('table tr').skip(1)) {
      final cells = tr.querySelectorAll('td');
      if (cells.length < 3) continue;
      final subj = WebFormsHelper.cleanText(cells[0].text);
      final sem = WebFormsHelper.cleanText(cells[1].text);
      final pctRaw = WebFormsHelper.cleanText(cells[2].text);
      final lower = subj.toLowerCase();
      if (subj.isEmpty ||
          lower.contains('no subject') ||
          lower.contains('no record') ||
          lower == 'subject') {
        continue;
      }
      final pct =
          double.tryParse(pctRaw.replaceAll(RegExp(r'[^\d.]'), '')) ?? 0.0;
      if (detectedSemester.isEmpty && sem.isNotEmpty && sem != '0') {
        detectedSemester = sem;
      }
      final codeMatch = RegExp(r'\b([A-Za-z0-9]{2,6}-?\d{3}[A-Za-z]?)\b')
          .firstMatch(subj);
      subjects.add(SubjectAttendance(
        subjectCode: codeMatch?.group(1) ?? subj.split(' ').first,
        subjectName: subj,
        delivered: 100,
        attended: pct.round().clamp(0, 100),
      ));
    }
    return (subjects: subjects, semester: detectedSemester);
  }

  /// Parses JSON array returned inside `{"d": "<JSON_ARRAY_STRING>"}` by
  /// `POST /frmStudentCourseWiseAttendanceSummary.aspx/GetReport`.
  List<SubjectAttendance> parseAttendanceJson(String webMethodResponseBody) {
    final decoded = jsonDecode(webMethodResponseBody);
    final d = decoded is Map<String, dynamic> ? decoded['d'] : decoded;
    final dynamic inner = d is String ? jsonDecode(d) : d;
    if (inner is! List<dynamic>) return const [];

    final result = <SubjectAttendance>[];
    for (final raw in inner) {
      if (raw is! Map<String, dynamic>) continue;
      final code = (raw['Code'] ?? '').toString().trim();
      final title = (raw['Title'] ?? '').toString().trim();
      if (code.isEmpty && title.isEmpty) continue;

      final totalDelv = _parseIntAny(raw['Total_Delv']);
      final eligDelv = _parseIntAny(raw['EligibilityDelivered']);
      final delivered = eligDelv > 0 ? eligDelv : totalDelv;
      final attended = _parseIntAny(raw['Total_Attd']);
      final eligAttd = _parseIntAny(raw['EligibilityAttended']);
      final rawDl = _parseIntAny(raw['DutyLeave']) +
          _parseIntAny(raw['DutyLeave_N_P']) +
          _parseIntAny(raw['DutyLeave_ADL']) +
          _parseIntAny(raw['DutyLeave_Others']);
      final ml = _parseIntAny(raw['MedicalLeave']);
      // Reconcile DL with CUIMS's official EligibilityAttended so overlapping
      // DutyLeave / DutyLeave_ADL sub-buckets are never double-counted.
      final dl = (eligAttd > 0 && eligAttd >= attended + ml)
          ? (eligAttd - attended - ml)
          : rawDl;
      final pracDelv = _parseIntAny(raw['Prac_Delv']);
      final trlDelv = _parseIntAny(raw['Trl_Delv']);
      final lecDelv = _parseIntAny(raw['Lec_Delv']);
      final type = (pracDelv > 0 && lecDelv == 0)
          ? 'P'
          : (trlDelv > 0 && lecDelv == 0 && pracDelv == 0 ? 'T' : 'L');

      result.add(SubjectAttendance(
        subjectCode: code,
        subjectName: title.isEmpty ? code : title,
        delivered: delivered,
        attended: attended,
        dutyLeave: dl,
        medicalLeave: ml,
        teacherName: (raw['name'] ?? '').toString().trim(),
        type: type,
        encryptCode: (raw['EncryptCode'] ?? '').toString().trim(),
      ));
    }
    return result;
  }

  /// Parses JSON returned by `POST /frmStudentCourseWiseAttendanceSummary.aspx/GetFullReport`,
  /// unwrapping the C# `Task<string>` envelope (`d.Result`).
  List<LectureEntry> parseFullAttendanceReportJson(
    String webMethodResponseBody, {
    required String subjectCode,
  }) {
    final decoded = jsonDecode(webMethodResponseBody);
    final d = decoded is Map<String, dynamic> ? decoded['d'] : decoded;
    final dynamic payload =
        d is Map<String, dynamic> && d.containsKey('Result') ? d['Result'] : d;
    if (payload == null) return const [];
    final dynamic inner = payload is String ? jsonDecode(payload) : payload;
    if (inner is! List<dynamic>) return const [];

    final entries = <LectureEntry>[];
    for (final raw in inner) {
      if (raw is! Map<String, dynamic>) continue;
      final attCode =
          (raw['AttendanceCode'] ?? '').toString().trim().toUpperCase();
      final attType =
          (raw['AttendanceType'] ?? 'L').toString().trim().toUpperCase();
      final status = switch (attCode) {
        'A' => LectureStatus.absent,
        'DL' || 'IDL' || 'ADL' || 'VDL' => LectureStatus.dutyLeave,
        'ML' => LectureStatus.medicalLeave,
        'H' => LectureStatus.holiday,
        _ => LectureStatus.present,
      };
      final type = attType == 'P' ? 'P' : (attType == 'L' ? 'L' : 'T');
      entries.add(LectureEntry(
        subjectCode: subjectCode,
        date: (raw['AttDate'] ?? '').toString().trim(),
        timeSlot: (raw['Timing'] ?? '').toString().trim(),
        status: status,
        topic: (raw['feedbacktext'] ?? '').toString().trim(),
        room: (raw['Section'] ?? '').toString().trim(),
        type: type,
      ));
    }
    return entries;
  }

  /// Parses `POST /StudentHome.aspx/DisplayAnnouncements` JSON response,
  /// stripping the `--IsNewAnnouncement--<flag>--IsNewAnnouncement--` wrapper
  /// and ignoring inline `<style>` / `<script>` tags and survey forms.
  List<NoticeItem> parseAnnouncementsWebMethod(String webMethodResponseBody) {
    final decoded = jsonDecode(webMethodResponseBody);
    final d =
        decoded is Map<String, dynamic> ? (decoded['d'] ?? '').toString() : '';
    if (d.isEmpty) return const [];
    final parts = d.split('--IsNewAnnouncement--');
    final html = parts.length >= 3 ? parts[2] : d;
    final doc = WebFormsHelper.parseHtml(html);

    // Strip embedded <style>, <script>, and form/survey nodes before extracting text.
    for (final noisy in doc.querySelectorAll('style, script, noscript, select')) {
      noisy.remove();
    }

    final list = <NoticeItem>[];
    final container = doc.querySelector('#div_Announcements, .div_Announcements');
    if (container == null) return const [];

    final cards = container.querySelectorAll(
      '.announcement-item, .panel, li, .media, > div > div',
    );
    final seen = <String>{};
    for (final el in cards) {
      if (el.querySelectorAll('form, select').isNotEmpty) continue;
      final idStr = (el.attributes['id'] ?? '').toLowerCase();
      if (idStr.contains('survey') ||
          idStr.contains('feedback') ||
          idStr.contains('referral')) {
        continue;
      }
      final heading =
          el.querySelector('h4, h5, h6, strong, b, .title, .announcement-title');
      final title = WebFormsHelper.cleanText(heading?.text ?? '');
      final fullText = WebFormsHelper.cleanText(el.text);
      if (fullText.length < 10) continue;
      final lower = fullText.toLowerCase();
      if (lower.contains('no announcement') || lower.contains('no record')) {
        continue;
      }
      final resolvedTitle = title.isNotEmpty
          ? title
          : (fullText.length > 90 ? '${fullText.substring(0, 90)}...' : fullText);
      if (!seen.add(resolvedTitle)) continue;

      final dateMatch = RegExp(
        r'\b\d{1,2}\s+[A-Za-z]{3,9}\s+\d{4}\b|\b\d{4}-\d{2}-\d{2}\b|\b\d{2}[/-]\d{2}[/-]\d{4}\b',
      ).firstMatch(fullText);
      list.add(NoticeItem(
        id: 'ann_${list.length}',
        title: resolvedTitle,
        body: fullText,
        date: dateMatch?.group(0) ?? '',
        category: 'Announcement',
      ));
    }

    if (list.isEmpty) {
      final rows = container.querySelectorAll('p, tr, div');
      for (final row in rows) {
        if (row.children.any((c) => c.localName == 'div')) continue;
        final text = WebFormsHelper.cleanText(row.text);
        if (text.length < 12 || !seen.add(text)) continue;
        final lower = text.toLowerCase();
        if (lower.contains('no announcement') || lower.contains('no record')) {
          continue;
        }
        list.add(NoticeItem(
          id: 'ann_${list.length}',
          title: text.length > 80 ? '${text.substring(0, 80)}...' : text,
          body: text,
          date: '',
          category: 'Announcement',
        ));
      }
    }
    return list;
  }

  /// Parses `POST /StudentHome.aspx/DisplayStudentMyMessages` JSON response,
  /// matching CUIMS's real `<div class="divStudentMyMessages"><div class="... imp-msg-list"><ul><li>`
  /// markup (class selector, NOT ID) and excluding `.imp-msg-footer` tab labels.
  List<NoticeItem> parseStudentMessagesWebMethod(String webMethodResponseBody) {
    final decoded = jsonDecode(webMethodResponseBody);
    final d =
        decoded is Map<String, dynamic> ? (decoded['d'] ?? '').toString() : '';
    if (d.isEmpty) return const [];
    final parts = d.split('----StudentMyMessages----');
    final html = parts.length >= 2 ? parts[1] : d;
    final doc = WebFormsHelper.parseHtml(html);

    for (final noisy in doc.querySelectorAll('style, script, noscript, .imp-msg-footer')) {
      noisy.remove();
    }

    final root = doc.querySelector(
      '.divStudentMyMessages .imp-msg-list, #divStudentMyMessages .imp-msg-list, .divStudentMyMessages, #divStudentMyMessages',
    );
    if (root == null) return const [];

    final list = <NoticeItem>[];
    final items = root.querySelectorAll('li, tr, p');
    final seen = <String>{};
    for (final el in items) {
      // Skip outer <li> when it simply wraps a nested <p> that will be parsed cleanly.
      if (el.localName == 'li' && el.querySelector('p') != null) continue;
      final fullText = WebFormsHelper.cleanText(el.text);
      final chunks = _splitNumberedMessages(fullText);
      final boldEl = el.querySelector('b, strong');
      final boldTxt = WebFormsHelper.cleanText(boldEl?.text ?? '');
      for (final chunk in chunks) {
        final rawText = chunk.replaceFirst(RegExp(r'^\d+\.\s*'), '').trim();
        if (rawText.length < 10 || !seen.add(rawText)) continue;
        final lower = rawText.toLowerCase();
        if (lower.contains('no message') ||
            lower.contains('no record') ||
            lower == 'leave message' ||
            lower == 'other message') {
          continue;
        }
        final dateMatch = RegExp(
          r'\b\d{1,2}\s+[A-Za-z]{3,9}\s+\d{4}\b|\b\d{4}-\d{2}-\d{2}\b|\b\d{2}[/-]\d{2}[/-]\d{4}\b',
        ).firstMatch(rawText);
        final title = rawText.length > 72 ? '${rawText.substring(0, 72)}...' : rawText;
        list.add(NoticeItem(
          id: 'msg_${list.length}',
          title: title,
          body: rawText,
          date: dateMatch?.group(0) ?? '',
          category: 'Important',
          sender: boldTxt.length <= 40 ? boldTxt : '',
        ));
      }
    }
    return list;
  }

  /// Splits numbered inline blocks (`1. ... 2. ...`) cleanly into individual messages.
  static List<String> _splitNumberedMessages(String text) {
    final clean = WebFormsHelper.cleanText(text);
    if (clean.isEmpty) return const [];
    final starts = RegExp(r'(?:^|\s)(\d+)\.\s+').allMatches(clean).toList();
    if (starts.length <= 1) return [clean];
    final out = <String>[];
    for (var i = 0; i < starts.length; i++) {
      final begin = starts[i].start;
      final end = i + 1 < starts.length ? starts[i + 1].start : clean.length;
      final part = clean.substring(begin, end).trim();
      if (part.isNotEmpty) out.add(part);
    }
    return out;
  }

  /// Extracts clean **Important Message** items from either a `StudentHome.aspx`
  /// HTML document or a `DisplayStudentMyMessages` HTML fragment.
  List<String> parseImportantMessagesHtml(String rawHtml) {
    if (rawHtml.trim().isEmpty) return const [];
    final parts = rawHtml.split('----StudentMyMessages----');
    final html = parts.length >= 2 ? parts[1] : rawHtml;
    final doc = WebFormsHelper.parseHtml(html);

    for (final noisy in doc.querySelectorAll('style, script, noscript, .imp-msg-footer')) {
      noisy.remove();
    }

    var root = doc.querySelector(
      '.divStudentMyMessages .imp-msg-list, #divStudentMyMessages .imp-msg-list, .divStudentMyMessages, #divStudentMyMessages',
    );
    if (root == null) {
      for (final portlet in doc.querySelectorAll('.portlet')) {
        final caption = WebFormsHelper.cleanText(
          portlet.querySelector('.portlet-caption, h3, h4')?.text ?? '',
        ).toLowerCase();
        if (caption.contains('important message')) {
          root = portlet.querySelector('.portlet-body') ?? portlet;
          break;
        }
      }
    }
    if (root == null) return const [];

    final out = <String>[];
    final seen = <String>{};
    for (final el in root.querySelectorAll('li, tr, p')) {
      if (el.localName == 'li' && el.querySelector('p') != null) continue;
      for (final chunk in _splitNumberedMessages(el.text)) {
        final cleaned = chunk.replaceFirst(RegExp(r'^\d+\.\s*'), '').trim();
        final lower = cleaned.toLowerCase();
        if (cleaned.length < 8 ||
            lower.contains('no message') ||
            lower.contains('no record') ||
            lower == 'leave message' ||
            lower == 'other message') {
          continue;
        }
        if (seen.add(cleaned)) out.add(cleaned);
      }
    }
    return out;
  }

  List<SubjectAttendance> parseAttendance(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final table = doc.querySelector(
      bundle.selector('attendanceGrid', '#SortTable'),
    );
    if (table == null) return const [];
    final rows = WebFormsHelper.extractTableRows(table);
    final result = <SubjectAttendance>[];

    for (final r in rows) {
      if (r.length < 5) continue;
      final code = r[0];
      final name = r[1];
      if (code.toLowerCase().contains('code') ||
          code.toLowerCase().contains('total') ||
          name.isEmpty) {
        continue;
      }

      if (r.length >= 11) {
        // Real CUIMS #SortTable 12-col layout:
        // [0] Code, [1] Title, [2] Total Delv, [3] Total Attd,
        // [4] IDL, [5] ADL, [6] VDL, [7] Medical Leave,
        // [8] Eligible Delivered, [9] Eligible Attended, [10] Eligible %, [11] View
        final delv = _parseInt(r[8]) > 0 ? _parseInt(r[8]) : _parseInt(r[2]);
        final attd = _parseInt(r[3]);
        final dl = _parseInt(r[4]) + _parseInt(r[5]) + _parseInt(r[6]);
        final ml = _parseInt(r[7]);
        result.add(SubjectAttendance(
          subjectCode: code,
          subjectName: name,
          delivered: delv,
          attended: attd,
          dutyLeave: dl,
          medicalLeave: ml,
        ));
      } else if (r.length >= 8) {
        result.add(SubjectAttendance(
          subjectCode: code,
          subjectName: name,
          type: _normalizeType(r[2]),
          teacherName: r[3],
          delivered: _parseInt(r[4]),
          attended: _parseInt(r[5]),
          dutyLeave: _parseInt(r[6]),
          medicalLeave: _parseInt(r[7]),
        ));
      } else {
        result.add(SubjectAttendance(
          subjectCode: code,
          subjectName: name,
          delivered: _parseInt(r[2]),
          attended: _parseInt(r[3]),
        ));
      }
    }
    return result;
  }

  List<TimetableSlot> parseTimetable(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);

    // Build Course Code -> Full Subject Name map from #ContentPlaceHolder1_grdCourseDetail.
    final titleByCode = <String, String>{};
    final detailTable = doc.querySelector(
      bundle.selector(
        'courseDetailGrid',
        '#ContentPlaceHolder1_grdCourseDetail',
      ),
    );
    for (final r in WebFormsHelper.extractTableRows(detailTable)) {
      if (r.length >= 2 && r[0].isNotEmpty && r[1].isNotEmpty) {
        titleByCode[r[0].toUpperCase()] = r[1];
      }
    }

    final slots = <TimetableSlot>[];
    final preferred = doc.querySelector(
      bundle.selector('timetableGrid', '#grdMain'),
    );
    final tables = preferred != null ? [preferred] : doc.querySelectorAll('table');

    for (final table in tables) {
      final rows = WebFormsHelper.extractTableRows(table, skipHeader: false);
      if (rows.length < 2) continue;
      final header = rows.first.map((h) => h.toLowerCase()).toList();
      final isTimeTable =
          header.any((h) => h.contains('timing') || h.contains('mon'));
      if (!isTimeTable) continue;

      final dayCols = <int, String>{};
      for (var c = 0; c < header.length; c++) {
        final day = _matchDay(header[c]);
        if (day != null) dayCols[c] = day;
      }
      if (dayCols.isEmpty) continue;

      for (var i = 1; i < rows.length; i++) {
        final row = rows[i];
        if (row.isEmpty) continue;
        final timeRange = _extractTimeRange(row[0]);
        for (final entry in dayCols.entries) {
          if (entry.key >= row.length) continue;
          final cell = row[entry.key];
          if (cell.isEmpty || cell == '-' || cell.toLowerCase() == 'free') {
            continue;
          }
          slots.add(_parseTimetableCell(
            day: entry.value,
            start: timeRange.$1,
            end: timeRange.$2,
            cellText: cell,
            titleByCode: titleByCode,
          ));
        }
      }
      if (slots.isNotEmpty) break;
    }
    return slots;
  }

  /// Parses `#accordion` from `frmStudentMarksView.aspx` (pair of `<h3>` + `<div><table>`).
  /// Supports fallback flat table layout if `#accordion` is absent.
  /// Extracts the active marks session label (e.g., `"Session 26271"`) and skips
  /// non-numeric summary rows such as `"- Grade"` (`Max. Marks: "-"`).
  List<SubjectMarks> parseMarks(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final selOpt = doc.querySelector(
      '${bundle.selector('marksSessionDropdown', '#ContentPlaceHolder1_wucStudentMarksView_ddlCAndPSession')} option[selected]',
    );
    final selVal = selOpt?.attributes['value']?.trim() ?? '';
    final sessionLabel = selVal.isNotEmpty
        ? 'Session $selVal'
        : WebFormsHelper.cleanText(selOpt?.text ?? '');

    final accordion = doc.querySelector(
      bundle.selector('marksAccordion', '#accordion'),
    );
    if (accordion != null) {
      final results = <SubjectMarks>[];
      final headers = accordion.querySelectorAll('h3');
      for (final h3 in headers) {
        final titleRaw = WebFormsHelper.cleanText(h3.text);
        if (titleRaw.isEmpty) continue;
        final codeMatch = RegExp(r'\(([A-Za-z0-9-]+)\)\s*$').firstMatch(titleRaw);
        final code = codeMatch?.group(1) ?? '';
        final name = codeMatch != null
            ? titleRaw.substring(0, codeMatch.start).trim()
            : titleRaw;

        Element? panel = h3.nextElementSibling;
        while (panel != null && panel.localName != 'div') {
          panel = panel.nextElementSibling;
        }
        final table = panel?.querySelector('table');
        if (table == null) continue;
        final comps = <MarkComponent>[];
        for (final r in WebFormsHelper.extractTableRows(table)) {
          if (r.length < 3) continue;
          final label = r[0];
          final labelLow = label.toLowerCase();
          if (label.isEmpty ||
              labelLow.contains('exam description') ||
              labelLow.contains('no record') ||
              labelLow == '- grade' ||
              labelLow == 'grade') {
            continue;
          }
          final maxVal = _parseDouble(r[1]);
          final maxIsNumeric = RegExp(r'^\d+(\.\d+)?$').hasMatch(r[1].trim());
          if (!maxIsNumeric || maxVal <= 0) {
            continue;
          }
          comps.add(MarkComponent(
            title: label,
            maxMarks: maxVal,
            obtained: _parseDouble(r[2]),
          ));
        }
        if (comps.isNotEmpty) {
          results.add(SubjectMarks(
            subjectCode: code.isEmpty ? name : code,
            subjectName: name,
            semester: sessionLabel,
            components: comps,
          ));
        }
      }
      if (results.isNotEmpty) return results;
    }

    // Legacy fallback table
    final table = doc.querySelector(
      bundle.selector('marksGrid', '#ContentPlaceHolder1_grdMain'),
    );
    final rows = WebFormsHelper.extractTableRows(table);
    final grouped = <String, List<MarkComponent>>{};
    final names = <String, String>{};
    for (final r in rows) {
      if (r.length < 5) continue;
      final code = r[0];
      if (code.toLowerCase().contains('code') || code.isEmpty) continue;
      names[code] = r[1];
      grouped.putIfAbsent(code, () => []).add(MarkComponent(
            title: r[2],
            maxMarks: _parseDouble(r[3]),
            obtained: _parseDouble(r[4]),
            weightage: r.length > 5 ? _parseDouble(r[5]) : 0.0,
          ));
    }
    return grouped.entries
        .map((e) => SubjectMarks(
              subjectCode: e.key,
              subjectName: names[e.key] ?? e.key,
              semester: sessionLabel,
              components: e.value,
            ))
        .toList();
  }

  List<SubjectMarks> parseMarksFromDelta(String deltaResponse) {
    final buf = StringBuffer();
    for (final part in WebFormsHelper.parseUpdatePanelDelta(deltaResponse)) {
      if (part.type == 'updatePanel') buf.writeln(part.content);
    }
    final html = buf.isEmpty ? deltaResponse : buf.toString();
    return parseMarks(html);
  }

  /// Parses ALL semesters rendered inside `#ContentPlaceHolder1_wucResult1_dlResult`,
  /// reading each semester's real `SGPA : <X.XX>` and overall `#ContentPlaceHolder1_wucResult1_lblCGPA`.
  /// Returns semesters sorted ascending chronologically (`Sem 1`, `Sem 2`, ...).
  List<SemesterResult> parseResults(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final cgpaText = WebFormsHelper.textBySelector(
      doc,
      bundle.selector('resultCgpaLabel', '#ContentPlaceHolder1_wucResult1_lblCGPA'),
    );
    final overallCgpa =
        _parseDouble(RegExp(r'\d+(?:\.\d+)?').firstMatch(cgpaText)?.group(0) ?? '0');

    final container = doc.querySelector(
      bundle.selector('resultContainer', '#ContentPlaceHolder1_wucResult1_dlResult'),
    );
    if (container == null) return const [];

    final parsed = <SemesterResult>[];
    final stickyHeaders = container.querySelectorAll('[id*="_div_sticky_"]');

    if (stickyHeaders.isNotEmpty) {
      for (final hdr in stickyHeaders) {
        final idxMatch = RegExp(r'_div_sticky_(\d+)$').firstMatch(hdr.id);
        final idx = idxMatch?.group(1);
        final hdrText = WebFormsHelper.cleanText(hdr.text);
        final semSpan = idx == null
            ? hdr.querySelector('[id*="_lblSem_"]')
            : container.querySelector('#ContentPlaceHolder1_wucResult1_dlResult_lblSem_$idx');
        final semVal = WebFormsHelper.cleanText(semSpan?.text ?? '').isNotEmpty
            ? WebFormsHelper.cleanText(semSpan!.text)
            : (RegExp(r'Semester\s*:\s*([A-Za-z0-9]+)', caseSensitive: false)
                    .firstMatch(hdrText)
                    ?.group(1) ??
                '');
        final sgpaVal = _parseDouble(
          RegExp(r'SGPA\s*:\s*(\d+(?:\.\d+)?)', caseSensitive: false)
                  .firstMatch(hdrText)
                  ?.group(1) ??
              '0',
        );

        final table = idx == null
            ? hdr.nextElementSibling?.querySelector('table')
            : container.querySelector(
                '#ContentPlaceHolder1_wucResult1_dlResult_Repeater1_$idx',
              );
        final subjects = _parseResultSubjectTable(table);
        if (subjects.isEmpty) continue;
        parsed.add(SemesterResult(
          semester: semVal.isEmpty ? 'Sem ${parsed.length + 1}' : 'Sem $semVal',
          session: '',
          sgpa: sgpaVal > 0 ? sgpaVal : overallCgpa,
          cgpa: overallCgpa > 0 ? overallCgpa : sgpaVal,
          subjects: subjects,
        ));
      }
    } else {
      // Legacy fallback: single table inside dlResult
      final subjects = _parseResultSubjectTable(container.querySelector('table'));
      if (subjects.isNotEmpty) {
        final semLabel = WebFormsHelper.textBySelector(
          doc,
          '#ContentPlaceHolder1_wucResult1_dlResult_lblSem_0',
        );
        parsed.add(SemesterResult(
          semester: semLabel.isEmpty ? 'Latest' : 'Sem $semLabel',
          session: '',
          sgpa: overallCgpa,
          cgpa: overallCgpa,
          subjects: subjects,
        ));
      }
    }

    if (parsed.isEmpty) return const [];
    // CUIMS renders newest semester first; sort ascending so charts & latestCgpa align.
    parsed.sort((a, b) {
      final na = int.tryParse(RegExp(r'\d+').firstMatch(a.semester)?.group(0) ?? '');
      final nb = int.tryParse(RegExp(r'\d+').firstMatch(b.semester)?.group(0) ?? '');
      if (na != null && nb != null) return na.compareTo(nb);
      return 0;
    });
    return parsed;
  }

  static String _normalizeBannerToken(String raw) =>
      raw.toLowerCase().replaceAll(RegExp(r'[\s\-–—_]+'), '');

  static final List<String> _emptyResultPhrases = const [
    'no record found',
    'no result found',
    'result not declared',
    'not available',
    'record not found',
    'data not found',
  ];

  static bool _containsEmptyResultPhrase(String text) {
    final low = text.toLowerCase();
    return _emptyResultPhrases.any(low.contains);
  }

  /// Detects empty/unavailable result alerts embedded in `<script>` blocks
  /// (e.g., `alert('No Record Found')`) as well as visible validation spans and
  /// the result container itself — even when ASP.NET leaves a stale table in DOM.
  bool _hasEmptyResultSignal(Document doc, Element? container) {
    for (final script in doc.querySelectorAll('script')) {
      final src = script.text;
      if (src.isEmpty) continue;
      for (final match in RegExp(
        r'''(?:alert|swal|showMessage|toastr\.\w+)\s*\(\s*(['"`])([\s\S]*?)\1''',
        caseSensitive: false,
      ).allMatches(src)) {
        final msg = match.group(2) ?? '';
        if (_containsEmptyResultPhrase(msg)) return true;
      }
    }

    for (final el in doc.querySelectorAll(
      '[id*="lblMsg"], [id*="lblMessage"], [id*="lblError"], [id*="lblNoRecord"], .alert, .text-danger',
    )) {
      if (_containsEmptyResultPhrase(WebFormsHelper.cleanText(el.text))) {
        return true;
      }
    }

    final scopedText = WebFormsHelper.cleanText(container?.text ?? '');
    if (_containsEmptyResultPhrase(scopedText)) return true;
    return false;
  }

  String _extractResultBanner(Document doc) {
    final primary = WebFormsHelper.textBySelector(
      doc,
      bundle.selector(
        'resultBannerLabel',
        '#ContentPlaceHolder1_wucResult1_lblResult',
      ),
    );
    if (primary.isNotEmpty) return primary;
    for (final sel in const [
      '[id*="wucResult1_lblResult"]',
      '[id*="lblResultHeading"]',
      '[id*="lblResultTitle"]',
    ]) {
      final txt = WebFormsHelper.textBySelector(doc, sel);
      if (txt.isNotEmpty) return txt;
    }
    return '';
  }

  /// Verifies that the rendered `result.aspx` banner matches the requested
  /// `(session, category)` rather than echoing `"Student's Final Result"` or a
  /// stale `<Category> - <Session>` heading from a previous ViewState.
  bool _bannerMatchesRequest({
    required String bannerText,
    required String requestedSession,
    required String requestedCategory,
  }) {
    final clean = WebFormsHelper.cleanText(bannerText).replaceAll('’', "'");
    if (clean.isEmpty) return true;
    final low = clean.toLowerCase();
    if (low.contains("student's final result") || low.contains('final result')) {
      return false;
    }

    final normReqSess = _normalizeBannerToken(requestedSession);
    final normReqCat = _normalizeBannerToken(requestedCategory);
    if (normReqSess.isEmpty && normReqCat.isEmpty) return true;

    // Split on spaced separator (` - `, ` – `, ` — `, ` : `) so hyphens inside
    // session names like `Dec-2026` stay intact.
    final spacedParts = clean.split(RegExp(r'\s+[-–—:]\s+'));
    if (spacedParts.length >= 2) {
      final left = _normalizeBannerToken(spacedParts.first);
      final right = _normalizeBannerToken(spacedParts.sublist(1).join(' '));
      final matchesDirect = left == normReqCat && right == normReqSess;
      final matchesFlipped = left == normReqSess && right == normReqCat;
      return matchesDirect || matchesFlipped;
    }

    // Also validate compact headings such as `Regular-Dec-2026`.
    if (RegExp(r'20\d{2}').hasMatch(clean)) {
      final normBanner = _normalizeBannerToken(clean);
      return normBanner == '$normReqCat$normReqSess' ||
          normBanner == '$normReqSess$normReqCat';
    }
    return true;
  }

  /// Parses Session-mode results (`Result Type = Session`) from `result.aspx`,
  /// handling `Internal Marks`, `External Marks`, blank `SGPA :`, computing
  /// `estimatedSgpa` via [ResultGradeCalculator] whenever `SGPA :` is blank,
  /// and rejecting stale ASP.NET WebForms ViewState echoes via banner and
  /// alert/validation checks.
  List<SessionResultEntry> parseSessionResults(
    String rawHtml, {
    required String session,
    required String category,
    DateTime? fetchedAt,
  }) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final container = doc.querySelector(
      bundle.selector(
        'resultContainer',
        '#ContentPlaceHolder1_wucResult1_dlResult',
      ),
    );
    if (_hasEmptyResultSignal(doc, container)) {
      return const [];
    }
    final banner = _extractResultBanner(doc);
    if (!_bannerMatchesRequest(
      bannerText: banner,
      requestedSession: session,
      requestedCategory: category,
    )) {
      return const [];
    }
    if (container == null) {
      return const [];
    }

    final timestamp = fetchedAt ?? DateTime.now();
    final entries = <SessionResultEntry>[];
    final stickyHeaders = container.querySelectorAll('[id*="_div_sticky_"]');

    if (stickyHeaders.isNotEmpty) {
      for (final hdr in stickyHeaders) {
        final idxMatch = RegExp(r'_div_sticky_(\d+)$').firstMatch(hdr.id);
        final idx = idxMatch?.group(1);
        final hdrText = WebFormsHelper.cleanText(hdr.text);
        final semSpan = idx == null
            ? hdr.querySelector('[id*="_lblSem_"]')
            : container.querySelector(
                '#ContentPlaceHolder1_wucResult1_dlResult_lblSem_$idx',
              );
        final semVal = WebFormsHelper.cleanText(semSpan?.text ?? '').isNotEmpty
            ? WebFormsHelper.cleanText(semSpan!.text)
            : (RegExp(r'Semester\s*:\s*([A-Za-z0-9]+)', caseSensitive: false)
                    .firstMatch(hdrText)
                    ?.group(1) ??
                '');
        final sgpaRaw = RegExp(
          r'SGPA\s*:\s*([0-9]+(?:\.[0-9]+)?)',
          caseSensitive: false,
        ).firstMatch(hdrText)?.group(1);
        final parsedSgpa = sgpaRaw != null ? double.tryParse(sgpaRaw) : null;
        final validSgpa =
            (parsedSgpa != null && parsedSgpa > 0) ? parsedSgpa : null;

        final table = idx == null
            ? hdr.nextElementSibling?.querySelector('table')
            : (container.querySelector(
                  '#ContentPlaceHolder1_wucResult1_dlResult_Repeater1_$idx',
                ) ??
                hdr.querySelector('table'));
        final subjects = _parseResultSubjectTable(table);
        if (subjects.isEmpty) continue;
        final estimated = validSgpa == null
            ? ResultGradeCalculator.estimateSgpa(subjects)
            : null;
        entries.add(SessionResultEntry(
          session: session.trim(),
          category: category.trim().isEmpty ? 'Regular' : category.trim(),
          semester:
              semVal.isEmpty ? 'Sem ${entries.length + 1}' : 'Sem $semVal',
          sgpa: validSgpa,
          estimatedSgpa: estimated,
          subjects: subjects,
          fetchedAt: timestamp,
        ));
      }
    } else {
      // Fallback: single table inside dlResult
      final subjects = _parseResultSubjectTable(container.querySelector('table'));
      if (subjects.isNotEmpty) {
        final fullText = WebFormsHelper.cleanText(container.text);
        final semLabel = WebFormsHelper.textBySelector(
          doc,
          '#ContentPlaceHolder1_wucResult1_dlResult_lblSem_0',
        );
        final semFallback = semLabel.isNotEmpty
            ? semLabel
            : (RegExp(r'Semester\s*:\s*([A-Za-z0-9]+)', caseSensitive: false)
                    .firstMatch(fullText)
                    ?.group(1) ??
                '');
        final sgpaRaw = RegExp(
          r'SGPA\s*:\s*([0-9]+(?:\.[0-9]+)?)',
          caseSensitive: false,
        ).firstMatch(fullText)?.group(1);
        final parsedSgpa = sgpaRaw != null ? double.tryParse(sgpaRaw) : null;
        final validSgpa =
            (parsedSgpa != null && parsedSgpa > 0) ? parsedSgpa : null;
        final estimated = validSgpa == null
            ? ResultGradeCalculator.estimateSgpa(subjects)
            : null;
        entries.add(SessionResultEntry(
          session: session.trim(),
          category: category.trim().isEmpty ? 'Regular' : category.trim(),
          semester: semFallback.isEmpty ? 'Latest' : 'Sem $semFallback',
          sgpa: validSgpa,
          estimatedSgpa: estimated,
          subjects: subjects,
          fetchedAt: timestamp,
        ));
      }
    }

    entries.sort((a, b) {
      final na =
          int.tryParse(RegExp(r'\d+').firstMatch(a.semester)?.group(0) ?? '');
      final nb =
          int.tryParse(RegExp(r'\d+').firstMatch(b.semester)?.group(0) ?? '');
      if (na != null && nb != null) return nb.compareTo(na);
      return 0;
    });
    return entries;
  }

  List<SubjectGrade> _parseResultSubjectTable(Element? table) {
    if (table == null) return const [];
    final allRows = WebFormsHelper.extractTableRows(table, skipHeader: false);
    if (allRows.isEmpty) return const [];

    int? codeIdx;
    int? nameIdx;
    int? internalIdx;
    int? externalIdx;
    int? creditsIdx;
    int? gradeIdx;
    var dataStart = 0;

    for (var i = 0; i < allRows.length; i++) {
      final rowLow = allRows[i].map((c) => c.toLowerCase().trim()).toList();
      final looksHeader = rowLow.any(
            (c) =>
                c.contains('subject code') ||
                c.contains('course code') ||
                c == 'code',
          ) &&
          rowLow.any((c) => c.contains('grade') || c.contains('credit'));
      if (!looksHeader) continue;

      for (var col = 0; col < rowLow.length; col++) {
        final h = rowLow[col];
        if (codeIdx == null &&
            (h.contains('subject code') ||
                h.contains('course code') ||
                h == 'code')) {
          codeIdx = col;
        } else if (nameIdx == null &&
            (h.contains('subject name') ||
                h.contains('course name') ||
                h == 'subject' ||
                h.contains('title'))) {
          nameIdx = col;
        } else if (internalIdx == null &&
            (h.contains('internal') || h.startsWith('int.'))) {
          internalIdx = col;
        } else if (externalIdx == null &&
            (h.contains('external') || h.startsWith('ext.'))) {
          externalIdx = col;
        } else if (creditsIdx == null && h.contains('credit')) {
          creditsIdx = col;
        } else if (gradeIdx == null && h.contains('grade')) {
          gradeIdx = col;
        }
      }
      dataStart = i + 1;
      break;
    }

    final subjects = <SubjectGrade>[];
    for (var i = dataStart; i < allRows.length; i++) {
      final r = allRows[i];
      if (r.length < 4) continue;
      final joinedLow = r.join(' ').toLowerCase();
      if (joinedLow.contains('no record') ||
          joinedLow.contains('no result') ||
          joinedLow.contains('result not declared')) {
        continue;
      }

      int cIdx = codeIdx ?? 0;
      int nIdx = nameIdx ?? 1;
      int? iIdx = internalIdx;
      int? eIdx = externalIdx;
      int crIdx;
      int gIdx;

      if (creditsIdx != null && gradeIdx != null) {
        crIdx = creditsIdx;
        gIdx = gradeIdx;
      } else if (r.length >= 6) {
        iIdx ??= 2;
        eIdx ??= 3;
        crIdx = 4;
        gIdx = 5;
      } else {
        crIdx = 2;
        gIdx = 3;
      }

      if (cIdx >= r.length || nIdx >= r.length || crIdx >= r.length || gIdx >= r.length) {
        continue;
      }
      final code = r[cIdx].trim();
      final codeLow = code.toLowerCase();
      if (code.isEmpty ||
          codeLow.contains('subject code') ||
          codeLow.contains('course code') ||
          codeLow == 'code' ||
          codeLow == 'total') {
        continue;
      }
      subjects.add(SubjectGrade(
        subjectCode: code,
        subjectName: r[nIdx].trim(),
        credits: _parseDouble(r[crIdx]),
        grade: r[gIdx].trim(),
        internalMarks: (iIdx != null && iIdx < r.length)
            ? _parseNullableDouble(r[iIdx])
            : null,
        externalMarks: (eIdx != null && eIdx < r.length)
            ? _parseNullableDouble(r[eIdx])
            : null,
      ));
    }
    return subjects;
  }

  /// Parses `frmStudentDatesheet.aspx` (real 12-col layout + legacy 4-6 col fallback).
  /// Strictly scrubs Online-CBT auto-login URLs (`amcatglobal.aspiringminds.com/?data=...`)
  /// so embedded credentials/tokens are NEVER stored.
  List<ExamScheduleEntry> parseDateSheet(
    String rawHtml, {
    String category = 'Regular',
  }) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final panel = doc.querySelector(
      bundle.selector(
        'dateSheetPanel',
        '#ContentPlaceHolder1_wucStudentDateSheet_upPnale',
      ),
    );
    final table = panel?.querySelector('table') ?? doc.querySelector('table');
    if (table == null) return const [];

    final entries = <ExamScheduleEntry>[];
    final trs = table.querySelectorAll('tr');
    for (final tr in trs) {
      if (tr.querySelectorAll('th').isNotEmpty) continue;
      final tds = tr.querySelectorAll('td');
      if (tds.length < 4) continue;
      final cells = tds.map((c) => WebFormsHelper.cleanText(c.text)).toList();

      if (cells.length >= 10) {
        // Real 12-col layout:
        // [0] Exam Type, [1] datesheettype, [2] Course code, [3] Course Name,
        // [4] SlotNo, [5] UID, [6] New SlotNo, [7] Exam Date, [8] Exam Timing,
        // [9] Exam Venue (may contain auto-login CBT link!), [10] Mode, [11] Error Reporting
        final rawVenueHtml = tds[9].innerHtml;
        final rawVenueText = cells[9];
        final mode = cells.length > 10 ? cells[10] : '';
        final safeVenue = _scrubExamVenue(
          rawHtml: rawVenueHtml,
          rawText: rawVenueText,
          mode: mode,
        );
        final slotNo = _pickSlotNo(newSlot: cells[6], oldSlot: cells[4]);
        final formattedCategory = _formatExamCategory(
          examType: cells[0],
          dateSheetType: cells[1],
          fallback: category,
        );
        entries.add(ExamScheduleEntry(
          category: formattedCategory,
          subjectCode: cells[2],
          subjectName: cells[3],
          seatNo: slotNo,
          date: cells[7],
          timeSlot: cells[8],
          room: safeVenue,
        ));
      } else {
        final code = cells[0];
        if (code.toLowerCase().contains('code') || code.isEmpty) continue;
        final rawVenueHtml = tds.length > 4 ? tds[4].innerHtml : '';
        final rawVenueText = cells.length > 4 ? cells[4] : '';
        entries.add(ExamScheduleEntry(
          subjectCode: code,
          subjectName: cells[1],
          date: cells[2],
          timeSlot: cells[3],
          room: _scrubExamVenue(
            rawHtml: rawVenueHtml,
            rawText: rawVenueText,
            mode: category,
          ),
          seatNo: cells.length > 5 ? cells[5] : '',
          category: category,
        ));
      }
    }
    return entries;
  }

  static String _formatExamCategory({
    required String examType,
    required String dateSheetType,
    required String fallback,
  }) {
    String cleanMeaningful(String raw) {
      final c = WebFormsHelper.cleanText(raw);
      final low = c.toLowerCase();
      if (low.isEmpty || low == '-' || low == '--' || low == 'na' || low == 'n/a') {
        return '';
      }
      return c;
    }

    String normalizeStage(String raw) {
      if (raw.isEmpty) return '';
      final low = raw.toLowerCase();
      if (low == 'final') return 'Final';
      if (low == 'regular') return 'Regular';
      if (low == 'reappear') return 'Reappear';
      if (low == 'improvement') return 'Improvement';
      if (low == 'practical') return 'Practical';
      if (low == 'mid-term' || low == 'midterm') return 'Mid-Term';
      if (RegExp(r'^mst[\s\-_]?1$').hasMatch(low)) return 'MST-1';
      if (RegExp(r'^mst[\s\-_]?2$').hasMatch(low)) return 'MST-2';
      return raw;
    }

    final stage = normalizeStage(cleanMeaningful(dateSheetType));
    final type = normalizeStage(cleanMeaningful(examType));
    if (stage.isNotEmpty) {
      if (type.isNotEmpty &&
          type.toLowerCase() != 'regular' &&
          type.toLowerCase() != stage.toLowerCase()) {
        return '$stage · $type';
      }
      return stage;
    }
    if (type.isNotEmpty) return type;
    return fallback;
  }

  static String _pickSlotNo({required String newSlot, required String oldSlot}) {
    bool isMeaningful(String raw) {
      final clean = WebFormsHelper.cleanText(raw).toLowerCase();
      return clean.isNotEmpty &&
          clean != '-' &&
          clean != '--' &&
          clean != 'na' &&
          clean != 'n/a';
    }

    final n = WebFormsHelper.cleanText(newSlot);
    if (isMeaningful(n)) return n;
    final o = WebFormsHelper.cleanText(oldSlot);
    if (isMeaningful(o)) return o;
    return '';
  }

  String _scrubExamVenue({
    required String rawHtml,
    required String rawText,
    required String mode,
  }) {
    final cleanText = WebFormsHelper.cleanText(rawText);
    final lowerHtml = rawHtml.toLowerCase();
    final lowerText = cleanText.toLowerCase();
    final lowerMode = mode.toLowerCase();
    final isCbtToken = lowerHtml.contains('amcatglobal.aspiringminds.com') ||
        lowerHtml.contains('?data=') ||
        lowerHtml.contains('isautologin') ||
        lowerText.contains('online exam link') ||
        lowerText.contains('amcatglobal.aspiringminds.com') ||
        lowerText.contains('?data=') ||
        lowerMode.contains('cbt') ||
        lowerMode.contains('online');
    if (isCbtToken) {
      final blockMatch = RegExp(
        r'block\s*(?:no\.?)?\s*[-:]?\s*([A-Za-z0-9-]+)',
        caseSensitive: false,
      ).firstMatch(cleanText);
      if (blockMatch != null) {
        return 'Online-CBT (Block ${blockMatch.group(1)})';
      }
      return 'Online-CBT';
    }
    return cleanText;
  }

  List<CourseInfo> parseCourses(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final table = doc.querySelector(
          bundle.selector('coursesGrid', '#ContentPlaceHolder1_gvMyCourses'),
        ) ??
        doc.querySelector(
          bundle.selector(
            'courseDetailGrid',
            '#ContentPlaceHolder1_grdCourseDetail',
          ),
        );
    final rows = WebFormsHelper.extractTableRows(table);
    final list = <CourseInfo>[];
    for (final r in rows) {
      if (r.length < 3) continue;
      if (r[0].toLowerCase().contains('code') || r[0].isEmpty) continue;
      final isReal5Col =
          r.length >= 4 && double.tryParse(r[2].replaceAll(',', '').trim()) == null;
      if (isReal5Col) {
        // Real gvMyCourses: [0] Course Code, [1] Course Name, [2] Section, [3] Type, [4] Lecture Plan
        final codeLow = r[0].toLowerCase();
        if (codeLow == 'total' || codeLow.contains('no record')) continue;
        final lpCellHtml = table != null && list.length + 1 < table.querySelectorAll('tr').length
            ? _courseLpTarget(table, r[0])
            : '';
        list.add(CourseInfo(
          courseCode: r[0],
          courseName: r[1],
          credits: 0,
          section: r[2],
          category: r[3],
          coursePlanUrl: lpCellHtml,
        ));
      } else {
        list.add(CourseInfo(
          courseCode: r[0],
          courseName: r[1],
          credits: _parseDouble(r[2]),
          faculty: r.length > 3 ? r[3] : '',
          section: r.length > 4 ? r[4] : '',
        ));
      }
    }
    return list;
  }

  FeeSummary parseFeeStatements(String detailsHtml, String receiptsHtml) {
    final dDoc = WebFormsHelper.parseHtml(detailsHtml);
    final kv = _extractKeyValuePairs(dDoc);
    var demand = _parseDouble(kv['total demand'] ?? kv['total fee'] ?? '0');
    var paid = _parseDouble(kv['total paid'] ?? kv['amount paid'] ?? '0');
    var balance = _parseDouble(
      kv['balance'] ??
          kv['balance due'] ??
          '${(demand - paid).clamp(0, double.infinity)}',
    );
    var dueDate = kv['due date'] ?? '';

    // Parse CUIMS `Online Fee Payment History` (`rPaymentHistory`) inside RadPageView1
    // when no plain Balance Sheet totals are present in initial HTML.
    final onlinePayments = <FeeReceipt>[];
    var successCount = 0;
    var failedCount = 0;
    var onlinePaidSum = 0.0;
    for (final tr in dDoc.querySelectorAll('tr')) {
      final refEl = tr.querySelector('[id*="rPaymentHistory_lblTransactionREFNO_"]');
      if (refEl == null) continue;
      final refNo = WebFormsHelper.cleanText(refEl.text);
      final mode = WebFormsHelper.cleanText(
        tr.querySelector('[id*="rPaymentHistory_lblPaymentMode_"]')?.text ?? '',
      );
      final statusRaw = WebFormsHelper.cleanText(
        tr.querySelector('[id*="rPaymentHistory_lblTransactionResponse_"]')?.text ?? '',
      );
      final dayPart = WebFormsHelper.cleanText(
        tr.querySelector('.transactions-date')?.text ?? '',
      );
      final monthPart = WebFormsHelper.cleanText(
        tr.querySelector('.transactions-month')?.text ?? '',
      );
      final dateStr = [dayPart, monthPart].where((s) => s.isNotEmpty).join(' ');
      final rowText = WebFormsHelper.cleanText(tr.text);
      final amtMatch = RegExp(
        r'Total\s*:\s*(?:Rs\.?|INR|₹)?\s*([\d,]+(?:\.\d+)?)',
        caseSensitive: false,
      ).firstMatch(rowText);
      final amount = _parseDouble(amtMatch?.group(1) ?? '0');
      final isSuccess = statusRaw.toUpperCase().contains('SUCCESS');
      final isFailed = statusRaw.toUpperCase().contains('FAIL');
      if (isSuccess) {
        successCount++;
        onlinePaidSum += amount;
        onlinePayments.add(FeeReceipt(
          receiptNo: refNo,
          date: dateStr,
          head: 'Online Payment',
          amount: amount,
          mode: mode,
          status: 'Paid',
        ));
      } else if (isFailed) {
        failedCount++;
      }
    }
    if (paid == 0 && onlinePaidSum > 0) {
      paid = onlinePaidSum;
      if (demand == 0) demand = onlinePaidSum;
      balance = (demand - paid).clamp(0, double.infinity);
    }
    if (dueDate.isEmpty && (successCount > 0 || failedCount > 0)) {
      dueDate = '$successCount paid • $failedCount failed online';
    }

    final rDoc = WebFormsHelper.parseHtml(receiptsHtml);
    final table = rDoc.querySelector(
      bundle.selector(
        'receiptGrid',
        '#ContentPlaceHolder1_wucStudentAccountReceipt_gvAccountStudentReceiptList',
      ),
    );
    final rows = WebFormsHelper.extractTableRows(table);
    final receipts = <FeeReceipt>[];
    for (final r in rows) {
      if (r.length < 3) continue;
      final c0Low = r[0].toLowerCase();
      if (c0Low.contains('receipt') || c0Low.contains('financial') || r[0].isEmpty) {
        continue;
      }
      final isRealCuims = RegExp(r'^\d{4}-\d{4}$').hasMatch(r[0]);
      if (isRealCuims) {
        // Real gvAccountStudentReceiptList:
        // [0] Financial Year, [1] Receipt No, [2] Receipt Date, [3] Download
        receipts.add(FeeReceipt(
          semester: r[0],
          receiptNo: r[1],
          date: r[2],
          head: 'Official Receipt (${r[0]})',
          amount: 0,
          status: 'Paid',
        ));
      } else if (r.length >= 4) {
        receipts.add(FeeReceipt(
          receiptNo: r[0],
          date: r[1],
          head: r[2],
          amount: _parseDouble(r[3]),
          mode: r.length > 4 ? r[4] : '',
          status: r.length > 5 ? r[5] : 'Paid',
        ));
      }
    }
    receipts.addAll(onlinePayments);
    return FeeSummary(
      totalDemand: demand,
      totalPaid: paid,
      balanceDue: balance,
      dueDate: dueDate,
      receipts: receipts,
    );
  }

  HostelInfo parseHostel(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final kv = _extractKeyValuePairs(doc);
    final hostelName = kv['hostel name'] ?? kv['hostel'] ?? '';
    final status = (kv['hostel status'] ?? '').toLowerCase();
    final allocated = hostelName.isNotEmpty &&
        !hostelName.toLowerCase().contains('not allocated') &&
        !hostelName.toLowerCase().contains('n/a') &&
        !status.contains('not');
    return HostelInfo(
      isAllocated: allocated,
      hostelName: hostelName,
      roomNo: kv['room no'] ?? kv['room no.'] ?? kv['room'] ?? '',
      block: kv['block'] ?? kv['tower'] ?? kv['hostel reporting status'] ?? '',
      seaterType: kv['seater'] ?? kv['room type'] ?? '',
      wardenName: kv['warden'] ?? kv['warden name'] ?? '',
      wardenPhone: kv['warden contact'] ?? kv['warden phone'] ?? '',
      messName: kv['mess'] ?? kv['mess name'] ?? '',
      messTimings: kv['mess timings'] ?? '',
    );
  }

  List<MoocCoordinator> parseMoocCoordinators(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final table = doc.querySelector(
          bundle.selector('moocGrid', '#ContentPlaceHolder1_grdMoocs'),
        ) ??
        doc.querySelector('table');
    final rows = WebFormsHelper.extractTableRows(table);
    final list = <MoocCoordinator>[];
    for (final r in rows) {
      if (r.length < 2) continue;
      final c0Low = r[0].toLowerCase();
      if (c0Low.contains('dept') || c0Low.contains('institute') || r[0].isEmpty) {
        continue;
      }
      if (r.length >= 5) {
        // Real 7-col layout: [0] Institute, [1] Program, [2] Coordinator, [3] Email, [4] Phone, [5] Room, [6] Block
        if (r[2].trim().isEmpty) continue;
        list.add(MoocCoordinator(
          department: '${r[0].trim()} — ${r[1].trim()}'.trim(),
          coordinatorName: r[2].trim(),
          email: r[3].trim(),
          phone: r[4].trim(),
          platform: r.length >= 7
              ? 'Room ${r[5].trim()}, Block ${r[6].trim()}'
              : 'NPTEL / SWAYAM',
        ));
      } else {
        list.add(MoocCoordinator(
          department: r[0],
          coordinatorName: r[1],
          email: r.length > 2 ? r[2] : '',
          phone: r.length > 3 ? r[3] : '',
          platform: 'NPTEL / SWAYAM',
        ));
      }
    }
    return list;
  }

  List<NoticeItem> parseNotices(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final list = <NoticeItem>[];
    final items =
        doc.querySelectorAll('[id*="lvActiveNotice"] [id*="lbltitleActive"]');
    for (var i = 0; i < items.length; i++) {
      final title = WebFormsHelper.cleanText(items[i].text);
      if (title.isEmpty) continue;
      list.add(NoticeItem(
        id: 'notice_$i',
        title: title,
        body: title,
        date: '',
        category: 'Announcement',
      ));
    }
    return list;
  }

  /// Parses `Previous Leave` 6-col table from `frmStudentHostelLeave.aspx`:
  /// `[0] Applied on`, `[1] Name`, `[2] Type`, `[3] Purpose`, `[4] Remarks`, `[5] Action`.
  List<LeaveRecord> parseHostelLeaves(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final tables = doc.querySelectorAll('table');
    for (final table in tables) {
      final rows = WebFormsHelper.extractTableRows(table, skipHeader: false);
      if (rows.length < 2) continue;
      final hdr = rows.first.map((h) => h.toLowerCase()).toList();
      if (hdr.any((h) => h.contains('applied on')) &&
          hdr.any((h) => h.contains('purpose'))) {
        final out = <LeaveRecord>[];
        for (var i = 1; i < rows.length; i++) {
          final r = rows[i];
          if (r.length < 4) continue;
          final applied = r[0].trim();
          final type = r[2].trim();
          final purpose = r[3].trim();
          final remarks = r.length > 4 ? r[4].trim() : '';
          final joinedLow = '$applied $type $purpose $remarks'.toLowerCase();
          // Skip blank CUIMS placeholder rows (e.g. `["", "()", "", "", "", ""]`).
          if (applied.isEmpty && type.isEmpty && purpose.isEmpty) continue;
          if (joinedLow.contains('no record') ||
              joinedLow.contains('no data') ||
              joinedLow.contains('no leave')) {
            continue;
          }
          out.add(LeaveRecord(
            id: 'hl_$i',
            type: type.isEmpty ? 'Hostel Leave' : type,
            fromDate: applied,
            toDate: applied,
            reason: purpose,
            status: remarks.isNotEmpty ? remarks : 'Recorded',
          ));
        }
        return out;
      }
    }
    return const [];
  }

  List<LeaveRecord> parseLeaves(String rawHtml, {required String leaveType}) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final table = doc.querySelector('#ContentPlaceHolder1_grdMain') ??
        doc.querySelector('table');
    final rows = WebFormsHelper.extractTableRows(table);
    final list = <LeaveRecord>[];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      if (r.length < 4) continue;
      if (r[0].toLowerCase().contains('date') ||
          r[0].toLowerCase().contains('sr')) {
        continue;
      }
      list.add(LeaveRecord(
        id: '${leaveType}_$i',
        type: leaveType,
        fromDate: r[0],
        toDate: r[1],
        reason: r[2],
        status: r[3],
      ));
    }
    return list;
  }

  // --- Helpers ---

  String _courseLpTarget(Element table, String courseCode) {
    final targetNorm = normalizeCourseCode(courseCode);
    for (final tr in table.querySelectorAll('tr').skip(1)) {
      final tds = tr.querySelectorAll('td');
      if (tds.length < 5) continue;
      if (normalizeCourseCode(WebFormsHelper.cleanText(tds[0].text)) !=
          targetNorm) {
        continue;
      }
      final lpCell = tds[4];
      final lpHtml = lpCell.innerHtml;
      final lpLower = lpHtml.toLowerCase();
      if (!lpLower.contains('btndownloadlp') &&
          !lpLower.contains('__dopostback')) {
        break;
      }
      // Prefer exact ASP.NET __doPostBack('target','arg') extracted from href/onclick.
      final postBackRe = RegExp(
        r"__doPostBack\s*\(\s*'([^']+)'\s*,\s*'([^']*)'\s*\)",
        caseSensitive: false,
      );
      String eventTarget = '';
      String eventArg = '';
      for (final el in lpCell.querySelectorAll('a, input, button')) {
        for (final attr in ['href', 'onclick']) {
          final val = el.attributes[attr] ?? '';
          final m = postBackRe.firstMatch(val);
          if (m != null) {
            eventTarget = m.group(1)!.trim();
            eventArg = (m.group(2) ?? '').trim();
            break;
          }
        }
        if (eventTarget.isNotEmpty) break;
        final nameAttr = (el.attributes['name'] ?? '').trim();
        final idAttr = (el.attributes['id'] ?? '').toLowerCase();
        if (nameAttr.isNotEmpty &&
            (idAttr.contains('btndownloadlp') ||
                nameAttr.toLowerCase().contains('btndownloadlp'))) {
          eventTarget = nameAttr;
          break;
        }
      }
      if (eventTarget.isEmpty) {
        final rawMatch = postBackRe.firstMatch(lpHtml);
        if (rawMatch != null) {
          eventTarget = rawMatch.group(1)!.trim();
          eventArg = (rawMatch.group(2) ?? '').trim();
        }
      }
      final params = <String, String>{
        if (eventTarget.isNotEmpty) 'eventTarget': eventTarget,
        if (eventArg.isNotEmpty) 'eventArg': eventArg,
        if (courseCode.trim().isNotEmpty) 'code': courseCode.trim(),
      };
      if (params.isEmpty) return 'cuims://lecture-plan';
      final query = params.entries
          .map((e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
          .join('&');
      return 'cuims://lecture-plan?$query';
    }
    return '';
  }

  Map<String, String> _extractKeyValuePairs(Document doc) {
    final map = <String, String>{};
    for (final tr in doc.querySelectorAll('tr')) {
      final cells = tr.querySelectorAll('td, th');
      if (cells.length == 2) {
        final k = WebFormsHelper.cleanText(cells[0].text)
            .replaceAll(':', '')
            .toLowerCase();
        final v = WebFormsHelper.cleanText(cells[1].text);
        if (k.isNotEmpty && v.isNotEmpty) {
          map[k] = v;
        }
      }
    }
    return map;
  }

  TimetableSlot _parseTimetableCell({
    required String day,
    required String start,
    required String end,
    required String cellText,
    required Map<String, String> titleByCode,
  }) {
    // Real CUIMS cell format: `<CODE>:<L|P|T>::GP-<Group>: By <Faculty>(<Emp>) at <Room>`
    final liveMatch = RegExp(
      r'^([A-Za-z0-9-]+):([LPT])::(?:GP-([^:\s]+))?:\s*By\s+(.+?)\(([^)]*)\)\s*at\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(cellText);
    if (liveMatch != null) {
      final code = liveMatch.group(1)!.trim();
      final sType = liveMatch.group(2)!.toUpperCase();
      final group = (liveMatch.group(3) ?? '').trim();
      final teacher = liveMatch.group(4)!.trim();
      final room = liveMatch.group(6)!.trim();
      return TimetableSlot(
        dayOfWeek: day,
        startTime: start,
        endTime: end,
        subjectCode: code,
        subjectName: titleByCode[code.toUpperCase()] ?? code,
        sessionType: sType,
        group: group,
        teacherName: teacher,
        room: room,
      );
    }

    // Fallback for alternate/legacy cell formats
    final codeMatch = RegExp(
      r'\b(?:\d{2}[A-Z]{2,5}-?\d{3}[A-Z]?|[A-Z]{2,5}-?\d{3,4}[A-Z]?)\b',
    ).firstMatch(cellText);
    final code = codeMatch?.group(0) ?? '';
    final typeMatch = RegExp(r'\(([LPT])\)').firstMatch(cellText);
    final roomMatch =
        RegExp(r'Room[:\s-]*([A-Za-z0-9-]+)', caseSensitive: false)
            .firstMatch(cellText);
    return TimetableSlot(
      dayOfWeek: day,
      startTime: start,
      endTime: end,
      subjectCode: code,
      subjectName: titleByCode[code.toUpperCase()] ??
          cellText.split('(').first.trim(),
      sessionType: typeMatch?.group(1) ?? 'L',
      room: roomMatch?.group(1) ?? '',
    );
  }

  /// Parses CUIMS timetable time ranges (including afternoon slots like `1:40 - 2:30 PM`
  /// and noon-spanning slots like `11:10 - 12:00 PM`) into 24-hour `HH:mm`.
  (String, String) _extractTimeRange(String raw) {
    final matches = RegExp(r'(\d{1,2})[:.](\d{2})(?:\s*(AM|PM))?', caseSensitive: false)
        .allMatches(raw)
        .toList(growable: false);
    if (matches.length < 2) return ('09:30', '10:20');

    var sh = int.tryParse(matches[0].group(1)!) ?? 9;
    final sm = matches[0].group(2)!;
    final sMer = matches[0].group(3)?.toUpperCase();

    var eh = int.tryParse(matches[1].group(1)!) ?? 10;
    final em = matches[1].group(2)!;
    final eMer = matches[1].group(3)?.toUpperCase();

    if (eMer == 'PM' && eh < 12) eh += 12;
    if (eMer == 'AM' && eh == 12) eh = 0;

    if (sMer == 'PM' && sh < 12) {
      sh += 12;
    } else if (sMer == 'AM' && sh == 12) {
      sh = 0;
    } else if (sMer == null && eMer == 'PM' && sh < 8 && eh >= 12) {
      // Afternoon slots omit AM/PM on start time (`1:40 - 2:30 PM` -> 13:40 - 14:30),
      // while morning-to-noon (`11:10 - 12:00 PM`) stays 11:10 - 12:00.
      sh += 12;
    }

    return (
      '${sh.toString().padLeft(2, '0')}:$sm',
      '${eh.toString().padLeft(2, '0')}:$em',
    );
  }

  String? _matchDay(String header) {
    if (header.contains('mon')) return 'Mon';
    if (header.contains('tue')) return 'Tue';
    if (header.contains('wed')) return 'Wed';
    if (header.contains('thu')) return 'Thu';
    if (header.contains('fri')) return 'Fri';
    if (header.contains('sat')) return 'Sat';
    if (header.contains('sun')) return 'Sun';
    return null;
  }

  String _normalizeType(String raw) {
    final up = raw.toUpperCase();
    if (up.startsWith('P')) return 'P';
    if (up.startsWith('T')) return 'T';
    return 'L';
  }

  int _parseIntAny(Object? v) {
    if (v is num) return v.round();
    if (v == null) return 0;
    return _parseInt(v.toString());
  }

  int _parseInt(String s) =>
      int.tryParse(s.replaceAll(RegExp(r'[^\d-]'), '')) ?? 0;

  double _parseDouble(String s) =>
      double.tryParse(s.replaceAll(RegExp(r'[^\d.-]'), '')) ?? 0.0;

  double? _parseNullableDouble(String s) {
    final cleaned = s.trim();
    if (cleaned.isEmpty) return null;
    final low = cleaned.toLowerCase();
    if (low == '-' || low == '--' || low == 'na' || low == 'n/a' || low == 'ab') {
      return null;
    }
    final sanitized = cleaned.replaceAll(RegExp(r'[^\d.-]'), '');
    if (sanitized.isEmpty || sanitized == '-' || sanitized == '.') return null;
    return double.tryParse(sanitized);
  }
}
