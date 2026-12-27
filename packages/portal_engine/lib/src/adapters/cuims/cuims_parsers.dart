import 'dart:convert';
import 'package:html/dom.dart';
import '../../core/portal_bundle.dart';
import '../../models/academic_models.dart';
import '../../webforms/webforms_helper.dart';

/// Declarative selector-driven HTML parsers for CUIMS Mohali (`students.cuchd.in`).
/// Every CSS selector is read from [PortalBundle] so DOM updates can be patched remotely.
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

    final mentorBlock = doc.querySelector(
      bundle.selector('mentorBlock', '#ContentPlaceHolder1_divStudentMentorDetails'),
    );
    final mentorText = WebFormsHelper.cleanText(mentorBlock?.text ?? '');
    final emailMatch = RegExp(r'[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}')
        .firstMatch(mentorText);
    final phoneMatch = RegExp(r'\b[6-9]\d{9}\b').firstMatch(mentorText);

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
    final photoBase64 = rawSrc.startsWith('data:image')
        ? rawSrc.split(',').last
        : '';

    return StudentProfile(
      uid: pick('studentUidLabel', '#ctl00_ContentPlaceHolder1_lblUID', [
            'uid',
            'student id',
            'user id',
          ]).isNotEmpty
          ? pick('studentUidLabel', '#ctl00_ContentPlaceHolder1_lblUID', [
              'uid',
              'student id',
              'user id',
            ])
          : fallbackUid,
      name: pick('studentNameLabel', '#ctl00_ContentPlaceHolder1_lblName', [
        'name',
        'student name',
      ]),
      rollNo: pick('studentRollNoLabel', '#ctl00_ContentPlaceHolder1_lblRollNo', [
        'roll no',
        'roll no.',
        'university roll no',
      ]),
      registrationNo: pick(
        'studentRegNoLabel',
        '#ctl00_ContentPlaceHolder1_lblRegNo',
        ['reg no', 'registration no', 'registration no.'],
      ),
      program: pick('studentDegreeLabel', '#ctl00_ContentPlaceHolder1_lblDegree', [
        'program',
        'degree',
        'course',
      ]),
      branch: pick('studentBranchLabel', '#ctl00_ContentPlaceHolder1_lblBranch', [
        'branch',
        'department',
        'specialization',
      ]),
      section: pick(
        'studentSectionLabel',
        '#ctl00_ContentPlaceHolder1_lblSection',
        ['section', 'current section'],
      ),
      semester: pick(
        'studentSemesterLabel',
        '#ctl00_ContentPlaceHolder1_lblSemester',
        ['semester', 'current semester'],
      ),
      batch: kv['batch'] ?? kv['session'] ?? '',
      email: kv['email id'] ?? kv['email'] ?? kv['university email'] ?? '',
      phone: kv['mobile no.'] ?? kv['mobile no'] ?? kv['contact no'] ?? '',
      dateOfBirth: kv['date of birth'] ?? kv['dob'] ?? '',
      bloodGroup: kv['blood group'] ?? '',
      address: kv['address'] ?? kv['permanent address'] ?? '',
      mentorName: pick(
        'facultyAdvisorLabel',
        '#ctl00_ContentPlaceHolder1_lblFacultyAdvname',
        ['mentor', 'faculty advisor', 'mentor name'],
      ),
      mentorEmail: emailMatch?.group(0) ?? '',
      mentorPhone: phoneMatch?.group(0) ?? '',
      photoUrl: photoUrl,
      photoBase64: photoBase64,
    );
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

      final delivered = _parseIntAny(raw['EligibilityDelivered'] ?? raw['Total_Delv']);
      final attended = _parseIntAny(raw['Total_Attd']);
      final dl = _parseIntAny(raw['DutyLeave']) +
          _parseIntAny(raw['DutyLeave_N_P']) +
          _parseIntAny(raw['DutyLeave_ADL']) +
          _parseIntAny(raw['DutyLeave_Others']);
      final ml = _parseIntAny(raw['MedicalLeave']);
      final pracDelv = _parseIntAny(raw['Prac_Delv']);
      final trlDelv = _parseIntAny(raw['Trl_Delv']);
      final lecDelv = _parseIntAny(raw['Lec_Delv']);
      final type = (pracDelv > 0 && lecDelv == 0)
          ? 'P'
          : (trlDelv > 0 && lecDelv == 0 && pracDelv == 0 ? 'T' : 'L');

      result.add(SubjectAttendance(
        subjectCode: code,
        subjectName: title.isEmpty ? code : title,
        delivered: delivered > 0 ? delivered : _parseIntAny(raw['Total_Delv']),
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
      final attCode = (raw['AttendanceCode'] ?? '').toString().trim().toUpperCase();
      final attType = (raw['AttendanceType'] ?? 'L').toString().trim().toUpperCase();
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
  /// stripping the `--IsNewAnnouncement--<flag>--IsNewAnnouncement--` wrapper.
  List<NoticeItem> parseAnnouncementsWebMethod(String webMethodResponseBody) {
    final decoded = jsonDecode(webMethodResponseBody);
    final d = decoded is Map<String, dynamic> ? (decoded['d'] ?? '').toString() : '';
    if (d.isEmpty) return const [];
    final parts = d.split('--IsNewAnnouncement--');
    final html = parts.length >= 3 ? parts[2] : d;
    final doc = WebFormsHelper.parseHtml(html);

    final list = <NoticeItem>[];
    final cards = doc.querySelectorAll(
      '#div_Announcements .announcement-item, #div_Announcements .panel, #div_Announcements li, #div_Announcements > div > div',
    );
    final seen = <String>{};
    for (var i = 0; i < cards.length; i++) {
      final el = cards[i];
      if (el.querySelectorAll('form, select').isNotEmpty) continue;
      final idStr = (el.attributes['id'] ?? '').toLowerCase();
      if (idStr.contains('survey') || idStr.contains('feedback') || idStr.contains('referral')) {
        continue;
      }
      final heading = el.querySelector('h4, h5, h6, strong, .title, .announcement-title');
      final title = WebFormsHelper.cleanText(heading?.text ?? '');
      final fullText = WebFormsHelper.cleanText(el.text);
      if (title.isEmpty && fullText.length < 10) continue;
      final resolvedTitle = title.isNotEmpty
          ? title
          : (fullText.length > 90 ? '${fullText.substring(0, 90)}...' : fullText);
      if (!seen.add(resolvedTitle)) continue;

      final dateMatch = RegExp(r'\b\d{1,2}\s+[A-Za-z]{3,9}\s+\d{4}\b|\b\d{4}-\d{2}-\d{2}\b|\b\d{2}[/-]\d{2}[/-]\d{4}\b')
          .firstMatch(fullText);
      list.add(NoticeItem(
        id: 'ann_${list.length}',
        title: resolvedTitle,
        body: fullText,
        date: dateMatch?.group(0) ?? '',
        category: 'Announcement',
      ));
    }

    // Fallback: extract text paragraphs/rows inside #div_Announcements if card classes vary.
    if (list.isEmpty) {
      final container = doc.querySelector('#div_Announcements') ?? doc.body;
      final rows = container?.querySelectorAll('p, tr, .media') ?? const [];
      for (final row in rows) {
        final text = WebFormsHelper.cleanText(row.text);
        if (text.length < 12 || !seen.add(text)) continue;
        final lower = text.toLowerCase();
        if (lower.contains('no announcement') || lower.contains('no record')) continue;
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
  /// stripping the `----StudentMyMessages----` delimiters.
  List<NoticeItem> parseMyMessagesWebMethod(String webMethodResponseBody) {
    final decoded = jsonDecode(webMethodResponseBody);
    final d = decoded is Map<String, dynamic> ? (decoded['d'] ?? '').toString() : '';
    if (d.isEmpty) return const [];
    final parts = d.split('----StudentMyMessages----');
    final html = parts.length >= 2 ? parts[1] : d;
    final doc = WebFormsHelper.parseHtml(html);

    final list = <NoticeItem>[];
    final items = doc.querySelectorAll('#divStudentMyMessages li, #divStudentMyMessages tr, #divStudentMyMessages .media, #divStudentMyMessages p');
    final seen = <String>{};
    for (final el in items) {
      final text = WebFormsHelper.cleanText(el.text);
      if (text.length < 10 || !seen.add(text)) continue;
      final lower = text.toLowerCase();
      if (lower.contains('no message') || lower.contains('no record')) continue;
      list.add(NoticeItem(
        id: 'msg_${list.length}',
        title: text.length > 80 ? '${text.substring(0, 80)}...' : text,
        body: text,
        date: '',
        category: 'Important',
      ));
    }
    return list;
  }

  int _parseIntAny(Object? v) {
    if (v is num) return v.round();
    if (v == null) return 0;
    return _parseInt(v.toString());
  }

  List<SubjectAttendance> parseAttendance(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final table = doc.querySelector(
      bundle.selector('attendanceGrid', '#ContentPlaceHolder1_grdMain'),
    );
    final rows = WebFormsHelper.extractTableRows(table);
    final result = <SubjectAttendance>[];

    for (final r in rows) {
      if (r.length < 5) continue;
      // Flexible mapping supporting standard CUIMS column layouts:
      // [Code, Title, Type, Teacher?, Delivered, Attended, DL, ML, %]
      // or [Code, Title, Delivered, Attended, %]
      final code = r[0];
      final name = r[1];
      if (code.toLowerCase().contains('code') ||
          code.toLowerCase().contains('total') ||
          name.isEmpty) {
        continue;
      }

      if (r.length >= 8) {
        final delivered = _parseInt(r[4]);
        final attended = _parseInt(r[5]);
        final dl = _parseInt(r[6]);
        final ml = _parseInt(r[7]);
        result.add(SubjectAttendance(
          subjectCode: code,
          subjectName: name,
          type: _normalizeType(r[2]),
          teacherName: r[3],
          delivered: delivered,
          attended: attended,
          dutyLeave: dl,
          medicalLeave: ml,
        ));
      } else {
        final delivered = _parseInt(r[2]);
        final attended = _parseInt(r[3]);
        result.add(SubjectAttendance(
          subjectCode: code,
          subjectName: name,
          delivered: delivered,
          attended: attended,
        ));
      }
    }
    return result;
  }

  List<TimetableSlot> parseTimetable(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final slots = <TimetableSlot>[];
    final tables = doc.querySelectorAll('table');

    for (final table in tables) {
      final rows = WebFormsHelper.extractTableRows(table, skipHeader: false);
      if (rows.length < 2) continue;
      final header = rows.first.map((h) => h.toLowerCase()).toList();
      final isTimeTable = header.any((h) => h.contains('timing') || h.contains('mon'));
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
          ));
        }
      }
      if (slots.isNotEmpty) break;
    }
    return slots;
  }

  List<SubjectMarks> parseMarks(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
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
      final title = r[2];
      final maxM = _parseDouble(r[3]);
      final obt = _parseDouble(r[4]);
      final weight = r.length > 5 ? _parseDouble(r[5]) : 0.0;
      grouped.putIfAbsent(code, () => []).add(
            MarkComponent(
              title: title,
              obtained: obt,
              maxMarks: maxM,
              weightage: weight,
            ),
          );
    }

    return grouped.entries
        .map(
          (e) => SubjectMarks(
            subjectCode: e.key,
            subjectName: names[e.key] ?? e.key,
            components: e.value,
          ),
        )
        .toList();
  }

  List<SemesterResult> parseResults(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final cgpaText = WebFormsHelper.textBySelector(
      doc,
      bundle.selector('resultCgpaLabel', '#ContentPlaceHolder1_wucResult1_divCGPA'),
    );
    final overallCgpa =
        _parseDouble(RegExp(r'\d+(?:\.\d+)?').firstMatch(cgpaText)?.group(0) ?? '0');

    final container = doc.querySelector(
      bundle.selector('resultContainer', '#ContentPlaceHolder1_wucResult1_dlResult'),
    );
    if (container == null) return const [];

    final table = container.querySelector('table');
    final rows = WebFormsHelper.extractTableRows(table);
    final subjects = <SubjectGrade>[];
    for (final r in rows) {
      if (r.length < 4) continue;
      final code = r[0];
      if (code.toLowerCase().contains('code') || code.isEmpty) continue;
      subjects.add(SubjectGrade(
        subjectCode: code,
        subjectName: r[1],
        credits: _parseDouble(r[2]),
        grade: r[3],
      ));
    }
    if (subjects.isEmpty) return const [];

    final semLabel = WebFormsHelper.textBySelector(
      doc,
      '#ContentPlaceHolder1_wucResult1_dlResult_lblSem_0',
    );
    return [
      SemesterResult(
        semester: semLabel.isEmpty ? 'Latest' : semLabel,
        session: '',
        sgpa: overallCgpa,
        cgpa: overallCgpa,
        subjects: subjects,
      ),
    ];
  }

  List<ExamScheduleEntry> parseDateSheet(String rawHtml, {String category = 'Regular'}) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final panel = doc.querySelector(
      bundle.selector('dateSheetPanel', '#ContentPlaceHolder1_wucStudentDateSheet_upPnale'),
    );
    final table = panel?.querySelector('table') ?? doc.querySelector('table');
    final rows = WebFormsHelper.extractTableRows(table);
    final entries = <ExamScheduleEntry>[];

    for (final r in rows) {
      if (r.length < 4) continue;
      final code = r[0];
      if (code.toLowerCase().contains('code') || code.isEmpty) continue;
      entries.add(ExamScheduleEntry(
        subjectCode: code,
        subjectName: r[1],
        date: r[2],
        timeSlot: r[3],
        room: r.length > 4 ? r[4] : '',
        seatNo: r.length > 5 ? r[5] : '',
        category: category,
      ));
    }
    return entries;
  }

  List<CourseInfo> parseCourses(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final table = doc.querySelector(
          bundle.selector('coursesGrid', '#ContentPlaceHolder1_gvMyCourses'),
        ) ??
        doc.querySelector(
          bundle.selector('courseDetailGrid', '#ContentPlaceHolder1_grdCourseDetail'),
        );
    final rows = WebFormsHelper.extractTableRows(table);
    final list = <CourseInfo>[];
    for (final r in rows) {
      if (r.length < 3) continue;
      if (r[0].toLowerCase().contains('code') || r[0].isEmpty) continue;
      list.add(CourseInfo(
        courseCode: r[0],
        courseName: r[1],
        credits: _parseDouble(r[2]),
        faculty: r.length > 3 ? r[3] : '',
        section: r.length > 4 ? r[4] : '',
      ));
    }
    return list;
  }

  FeeSummary parseFeeStatements(String detailsHtml, String receiptsHtml) {
    final dDoc = WebFormsHelper.parseHtml(detailsHtml);
    final kv = _extractKeyValuePairs(dDoc);
    final demand = _parseDouble(kv['total demand'] ?? kv['total fee'] ?? '0');
    final paid = _parseDouble(kv['total paid'] ?? kv['amount paid'] ?? '0');
    final balance = _parseDouble(
      kv['balance'] ?? kv['balance due'] ?? '${(demand - paid).clamp(0, double.infinity)}',
    );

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
      if (r.length < 4) continue;
      if (r[0].toLowerCase().contains('receipt') || r[0].isEmpty) continue;
      receipts.add(FeeReceipt(
        receiptNo: r[0],
        date: r[1],
        head: r[2],
        amount: _parseDouble(r[3]),
        mode: r.length > 4 ? r[4] : '',
        status: r.length > 5 ? r[5] : 'Paid',
      ));
    }
    return FeeSummary(
      totalDemand: demand,
      totalPaid: paid,
      balanceDue: balance,
      dueDate: kv['due date'] ?? '',
      receipts: receipts,
    );
  }

  HostelInfo parseHostel(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final kv = _extractKeyValuePairs(doc);
    final hostelName = kv['hostel name'] ?? kv['hostel'] ?? '';
    return HostelInfo(
      isAllocated: hostelName.isNotEmpty,
      hostelName: hostelName,
      roomNo: kv['room no'] ?? kv['room no.'] ?? kv['room'] ?? '',
      block: kv['block'] ?? kv['tower'] ?? '',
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
    );
    final rows = WebFormsHelper.extractTableRows(table);
    final list = <MoocCoordinator>[];
    for (final r in rows) {
      if (r.length < 2) continue;
      if (r[0].toLowerCase().contains('dept') || r[0].isEmpty) continue;
      list.add(MoocCoordinator(
        department: r[0],
        coordinatorName: r[1],
        email: r.length > 2 ? r[2] : '',
        phone: r.length > 3 ? r[3] : '',
        platform: r.length > 4 ? r[4] : 'NPTEL / SWAYAM',
      ));
    }
    return list;
  }

  List<NoticeItem> parseNotices(String rawHtml) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final list = <NoticeItem>[];
    final items = doc.querySelectorAll('[id*="lvActiveNotice"] [id*="lbltitleActive"]');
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

  List<SubjectMarks> parseMarksFromDelta(String deltaResponse) {
    final buf = StringBuffer();
    for (final part in WebFormsHelper.parseUpdatePanelDelta(deltaResponse)) {
      if (part.type == 'updatePanel') buf.writeln(part.content);
    }
    final html = buf.isEmpty ? deltaResponse : buf.toString();
    return parseMarks(html);
  }

  List<LeaveRecord> parseHostelLeaves(String rawHtml) =>
      parseLeaves(rawHtml, leaveType: 'Hostel Leave');

  List<LeaveRecord> parseLeaves(String rawHtml, {required String leaveType}) {
    final doc = WebFormsHelper.parseHtml(rawHtml);
    final table = doc.querySelector('#ContentPlaceHolder1_grdMain') ??
        doc.querySelector('table');
    final rows = WebFormsHelper.extractTableRows(table);
    final list = <LeaveRecord>[];
    for (var i = 0; i < rows.length; i++) {
      final r = rows[i];
      if (r.length < 4) continue;
      if (r[0].toLowerCase().contains('date') || r[0].toLowerCase().contains('sr')) {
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
  }) {
    final codeMatch = RegExp(
      r'\b(?:\d{2}[A-Z]{2,5}-?\d{3}[A-Z]?|[A-Z]{2,5}-?\d{3,4}[A-Z]?)\b',
    ).firstMatch(cellText);
    final typeMatch = RegExp(r'\(([LPT])\)').firstMatch(cellText);
    final roomMatch = RegExp(r'Room[:\s-]*([A-Za-z0-9-]+)', caseSensitive: false)
        .firstMatch(cellText);
    return TimetableSlot(
      dayOfWeek: day,
      startTime: start,
      endTime: end,
      subjectCode: codeMatch?.group(0) ?? '',
      subjectName: cellText.split('(').first.trim(),
      sessionType: typeMatch?.group(1) ?? 'L',
      room: roomMatch?.group(1) ?? '',
    );
  }

  (String, String) _extractTimeRange(String raw) {
    final matches =
        RegExp(r'(\d{1,2})[:.](\d{2})').allMatches(raw).toList(growable: false);
    if (matches.length >= 2) {
      return (
        '${matches[0].group(1)!.padLeft(2, '0')}:${matches[0].group(2)}',
        '${matches[1].group(1)!.padLeft(2, '0')}:${matches[1].group(2)}',
      );
    }
    return ('09:30', '10:20');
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

  int _parseInt(String s) =>
      int.tryParse(s.replaceAll(RegExp(r'[^\d-]'), '')) ?? 0;

  double _parseDouble(String s) =>
      double.tryParse(s.replaceAll(RegExp(r'[^\d.-]'), '')) ?? 0.0;
}
