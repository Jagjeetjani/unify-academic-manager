import 'dart:convert';
import 'dart:typed_data';

/// Canonical student profile across any university portal.
class StudentProfile {
  const StudentProfile({
    required this.uid,
    required this.name,
    this.rollNo = '',
    this.registrationNo = '',
    this.program = '',
    this.branch = '',
    this.section = '',
    this.semester = '',
    this.batch = '',
    this.email = '',
    this.phone = '',
    this.dateOfBirth = '',
    this.bloodGroup = '',
    this.address = '',
    this.mentorName = '',
    this.mentorEmail = '',
    this.mentorPhone = '',
    this.mentorCabin = '',
    this.photoUrl = '',
    this.photoBase64 = '',
    this.validUpto = '',
  });

  final String uid;
  final String name;
  final String rollNo;
  final String registrationNo;
  final String program;
  final String branch;
  final String section;
  final String semester;
  final String batch;
  final String email;
  final String phone;
  final String dateOfBirth;
  final String bloodGroup;
  final String address;
  final String mentorName;
  final String mentorEmail;
  final String mentorPhone;
  final String mentorCabin;
  final String photoUrl;
  final String photoBase64;
  final String validUpto;

  StudentProfile copyWith({
    String? semester,
    String? section,
    String? program,
    String? branch,
    String? batch,
  }) =>
      StudentProfile(
        uid: uid,
        name: name,
        rollNo: rollNo,
        registrationNo: registrationNo,
        program: program ?? this.program,
        branch: branch ?? this.branch,
        section: section ?? this.section,
        semester: semester ?? this.semester,
        batch: batch ?? this.batch,
        email: email,
        phone: phone,
        dateOfBirth: dateOfBirth,
        bloodGroup: bloodGroup,
        address: address,
        mentorName: mentorName,
        mentorEmail: mentorEmail,
        mentorPhone: mentorPhone,
        mentorCabin: mentorCabin,
        photoUrl: photoUrl,
        photoBase64: photoBase64,
        validUpto: validUpto,
      );

  Map<String, dynamic> toJson() => {
        'uid': uid,
        'name': name,
        'rollNo': rollNo,
        'registrationNo': registrationNo,
        'program': program,
        'branch': branch,
        'section': section,
        'semester': semester,
        'batch': batch,
        'email': email,
        'phone': phone,
        'dateOfBirth': dateOfBirth,
        'bloodGroup': bloodGroup,
        'address': address,
        'mentorName': mentorName,
        'mentorEmail': mentorEmail,
        'mentorPhone': mentorPhone,
        'mentorCabin': mentorCabin,
        'photoUrl': photoUrl,
        'photoBase64': photoBase64,
        'validUpto': validUpto,
      };

  factory StudentProfile.fromJson(Map<String, dynamic> j) => StudentProfile(
        uid: j['uid'] as String? ?? '',
        name: j['name'] as String? ?? '',
        rollNo: j['rollNo'] as String? ?? '',
        registrationNo: j['registrationNo'] as String? ?? '',
        program: j['program'] as String? ?? '',
        branch: j['branch'] as String? ?? '',
        section: j['section'] as String? ?? '',
        semester: j['semester'] as String? ?? '',
        batch: j['batch'] as String? ?? '',
        email: j['email'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        dateOfBirth: j['dateOfBirth'] as String? ?? '',
        bloodGroup: j['bloodGroup'] as String? ?? '',
        address: j['address'] as String? ?? '',
        mentorName: j['mentorName'] as String? ?? '',
        mentorEmail: j['mentorEmail'] as String? ?? '',
        mentorPhone: j['mentorPhone'] as String? ?? '',
        mentorCabin: j['mentorCabin'] as String? ?? '',
        photoUrl: j['photoUrl'] as String? ?? '',
        photoBase64: j['photoBase64'] as String? ?? '',
        validUpto: j['validUpto'] as String? ?? '',
      );
}

/// Subject-wise attendance summary.
class SubjectAttendance {
  const SubjectAttendance({
    required this.subjectCode,
    required this.subjectName,
    required this.delivered,
    required this.attended,
    this.dutyLeave = 0,
    this.medicalLeave = 0,
    this.teacherName = '',
    this.type = 'L',
    this.credits = 0,
    this.lastMarkedDate = '',
    this.encryptCode = '',
  });

  final String subjectCode;
  final String subjectName;
  final int delivered;
  final int attended;
  final int dutyLeave;
  final int medicalLeave;
  final String teacherName;
  final String type; // L, P, T
  final double credits;
  final String lastMarkedDate;
  /// CUIMS encrypted course identifier required for `GetFullReport`.
  final String encryptCode;

  int get effectiveAttended => attended + dutyLeave + medicalLeave;

  double get percentage =>
      delivered <= 0 ? 100.0 : (effectiveAttended / delivered) * 100.0;

  double get rawPercentage =>
      delivered <= 0 ? 100.0 : (attended / delivered) * 100.0;

  int get absent => (delivered - effectiveAttended).clamp(0, delivered);

  Map<String, dynamic> toJson() => {
        'subjectCode': subjectCode,
        'subjectName': subjectName,
        'delivered': delivered,
        'attended': attended,
        'dutyLeave': dutyLeave,
        'medicalLeave': medicalLeave,
        'teacherName': teacherName,
        'type': type,
        'credits': credits,
        'lastMarkedDate': lastMarkedDate,
        'encryptCode': encryptCode,
      };

  factory SubjectAttendance.fromJson(Map<String, dynamic> j) =>
      SubjectAttendance(
        subjectCode: j['subjectCode'] as String? ?? '',
        subjectName: j['subjectName'] as String? ?? '',
        delivered: (j['delivered'] as num?)?.toInt() ?? 0,
        attended: (j['attended'] as num?)?.toInt() ?? 0,
        dutyLeave: (j['dutyLeave'] as num?)?.toInt() ?? 0,
        medicalLeave: (j['medicalLeave'] as num?)?.toInt() ?? 0,
        teacherName: j['teacherName'] as String? ?? '',
        type: j['type'] as String? ?? 'L',
        credits: (j['credits'] as num?)?.toDouble() ?? 0,
        lastMarkedDate: j['lastMarkedDate'] as String? ?? '',
        encryptCode: j['encryptCode'] as String? ?? '',
      );
}

enum LectureStatus { present, absent, dutyLeave, medicalLeave, holiday }

/// Individual lecture entry from the Full Attendance Report.
class LectureEntry {
  const LectureEntry({
    required this.subjectCode,
    required this.date,
    required this.timeSlot,
    required this.status,
    this.topic = '',
    this.teacherName = '',
    this.room = '',
    this.type = 'L',
  });

  final String subjectCode;
  final String date; // ISO yyyy-MM-dd
  final String timeSlot;
  final LectureStatus status;
  final String topic;
  final String teacherName;
  final String room;
  final String type;

  bool get countsAsPresent =>
      status == LectureStatus.present ||
      status == LectureStatus.dutyLeave ||
      status == LectureStatus.medicalLeave;

  Map<String, dynamic> toJson() => {
        'subjectCode': subjectCode,
        'date': date,
        'timeSlot': timeSlot,
        'status': status.name,
        'topic': topic,
        'teacherName': teacherName,
        'room': room,
        'type': type,
      };

  factory LectureEntry.fromJson(Map<String, dynamic> j) => LectureEntry(
        subjectCode: j['subjectCode'] as String? ?? '',
        date: j['date'] as String? ?? '',
        timeSlot: j['timeSlot'] as String? ?? '',
        status: LectureStatus.values.firstWhere(
          (e) => e.name == j['status'],
          orElse: () => LectureStatus.absent,
        ),
        topic: j['topic'] as String? ?? '',
        teacherName: j['teacherName'] as String? ?? '',
        room: j['room'] as String? ?? '',
        type: j['type'] as String? ?? 'L',
      );
}

/// Weekly timetable slot.
class TimetableSlot {
  const TimetableSlot({
    required this.dayOfWeek, // Mon..Sun
    required this.startTime, // HH:mm (24h)
    required this.endTime, // HH:mm (24h)
    required this.subjectCode,
    required this.subjectName,
    this.room = '',
    this.teacherName = '',
    this.group = '',
    this.sessionType = 'L', // L, P, T
  });

  final String dayOfWeek;
  final String startTime;
  final String endTime;
  final String subjectCode;
  final String subjectName;
  final String room;
  final String teacherName;
  final String group;
  final String sessionType;

  String get sessionTypeLabel => switch (sessionType.toUpperCase()) {
        'P' => 'Practical',
        'T' => 'Tutorial',
        _ => 'Lecture',
      };

  int get startMinutes => _parseMinutes(startTime);
  int get endMinutes => _parseMinutes(endTime);

  static int _parseMinutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length < 2) return 0;
    return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
  }

  /// Payload shape matching the Android HomeWidget TimetableRemoteViewsFactory.
  Map<String, dynamic> toWidgetJson() => {
        'subjectName': subjectName,
        'subjectCode': subjectCode,
        'teacher': teacherName,
        'time': '$startTime - $endTime',
        'room': room,
        'group': group,
        'sessionType': sessionType,
      };

  Map<String, dynamic> toJson() => {
        'dayOfWeek': dayOfWeek,
        'startTime': startTime,
        'endTime': endTime,
        'subjectCode': subjectCode,
        'subjectName': subjectName,
        'room': room,
        'teacherName': teacherName,
        'group': group,
        'sessionType': sessionType,
      };

  factory TimetableSlot.fromJson(Map<String, dynamic> j) => TimetableSlot(
        dayOfWeek: j['dayOfWeek'] as String? ?? 'Mon',
        startTime: j['startTime'] as String? ?? '09:30',
        endTime: j['endTime'] as String? ?? '10:20',
        subjectCode: j['subjectCode'] as String? ?? '',
        subjectName: j['subjectName'] as String? ?? '',
        room: j['room'] as String? ?? '',
        teacherName: j['teacherName'] as String? ?? '',
        group: j['group'] as String? ?? '',
        sessionType: j['sessionType'] as String? ?? 'L',
      );
}

class MarkComponent {
  const MarkComponent({
    required this.title,
    required this.obtained,
    required this.maxMarks,
    this.weightage = 0,
  });

  final String title;
  final double obtained;
  final double maxMarks;
  final double weightage;

  double get percentage => maxMarks <= 0 ? 0 : (obtained / maxMarks) * 100.0;

  Map<String, dynamic> toJson() => {
        'title': title,
        'obtained': obtained,
        'maxMarks': maxMarks,
        'weightage': weightage,
      };

  factory MarkComponent.fromJson(Map<String, dynamic> j) => MarkComponent(
        title: j['title'] as String? ?? '',
        obtained: (j['obtained'] as num?)?.toDouble() ?? 0,
        maxMarks: (j['maxMarks'] as num?)?.toDouble() ?? 0,
        weightage: (j['weightage'] as num?)?.toDouble() ?? 0,
      );
}

class SubjectMarks {
  const SubjectMarks({
    required this.subjectCode,
    required this.subjectName,
    required this.components,
    this.semester = '',
  });

  final String subjectCode;
  final String subjectName;
  final List<MarkComponent> components;
  final String semester;

  double get totalObtained =>
      components.fold(0.0, (sum, c) => sum + c.obtained);
  double get totalMax => components.fold(0.0, (sum, c) => sum + c.maxMarks);
  double get percentage =>
      totalMax <= 0 ? 0 : (totalObtained / totalMax) * 100.0;

  Map<String, dynamic> toJson() => {
        'subjectCode': subjectCode,
        'subjectName': subjectName,
        'semester': semester,
        'components': components.map((c) => c.toJson()).toList(),
      };

  factory SubjectMarks.fromJson(Map<String, dynamic> j) => SubjectMarks(
        subjectCode: j['subjectCode'] as String? ?? '',
        subjectName: j['subjectName'] as String? ?? '',
        semester: j['semester'] as String? ?? '',
        components: (j['components'] as List<dynamic>? ?? [])
            .map((e) => MarkComponent.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class SubjectGrade {
  const SubjectGrade({
    required this.subjectCode,
    required this.subjectName,
    required this.credits,
    required this.grade,
    this.gradePoints,
    this.internalMarks,
    this.externalMarks,
  });

  final String subjectCode;
  final String subjectName;
  final double credits;
  final String grade;
  final double? gradePoints;
  final double? internalMarks;
  final double? externalMarks;

  SubjectGrade copyWith({
    String? subjectCode,
    String? subjectName,
    double? credits,
    String? grade,
    double? gradePoints,
    double? internalMarks,
    double? externalMarks,
  }) =>
      SubjectGrade(
        subjectCode: subjectCode ?? this.subjectCode,
        subjectName: subjectName ?? this.subjectName,
        credits: credits ?? this.credits,
        grade: grade ?? this.grade,
        gradePoints: gradePoints ?? this.gradePoints,
        internalMarks: internalMarks ?? this.internalMarks,
        externalMarks: externalMarks ?? this.externalMarks,
      );

  Map<String, dynamic> toJson() => {
        'subjectCode': subjectCode,
        'subjectName': subjectName,
        'credits': credits,
        'grade': grade,
        'gradePoints': gradePoints,
        if (internalMarks != null) 'internalMarks': internalMarks,
        if (externalMarks != null) 'externalMarks': externalMarks,
      };

  factory SubjectGrade.fromJson(Map<String, dynamic> j) => SubjectGrade(
        subjectCode: j['subjectCode'] as String? ?? '',
        subjectName: j['subjectName'] as String? ?? '',
        credits: (j['credits'] as num?)?.toDouble() ?? 0,
        grade: j['grade'] as String? ?? 'F',
        gradePoints: (j['gradePoints'] as num?)?.toDouble(),
        internalMarks: (j['internalMarks'] as num?)?.toDouble(),
        externalMarks: (j['externalMarks'] as num?)?.toDouble(),
      );
}

/// Session-level result record fetched from `result.aspx` (`Result Type = Session`),
/// supporting `Regular`, `Reappear`, `Improvement`, and related CUIMS categories.
class SessionResultEntry {
  const SessionResultEntry({
    required this.session,
    required this.category,
    required this.semester,
    this.sgpa,
    this.estimatedSgpa,
    required this.subjects,
    required this.fetchedAt,
  });

  final String session;
  final String category;
  final String semester;
  final double? sgpa;
  final double? estimatedSgpa;
  final List<SubjectGrade> subjects;
  final DateTime fetchedAt;

  double get totalCredits => subjects.fold(0.0, (sum, s) => sum + s.credits);

  double? get effectiveSgpa => sgpa ?? estimatedSgpa;

  bool get isRegular {
    final c = category.trim().toLowerCase();
    return c.isEmpty || c == 'regular';
  }

  bool get isReappearOrImprovement {
    final c = category.trim().toLowerCase();
    return c.contains('reappear') ||
        c.contains('re-appear') ||
        c.contains('improv') ||
        c.contains('special') ||
        c.contains('backlog') ||
        c.contains('golden') ||
        c.contains('yearback');
  }

  /// Deterministic content fingerprint based on normalized semester and sorted
  /// subject rows (`code|internalMarks|externalMarks|credits|grade`).
  String get contentFingerprint {
    final semKey = RegExp(r'\d+').firstMatch(semester)?.group(0) ??
        semester.trim().toLowerCase();
    final rows = subjects.map((s) {
      final code = s.subjectCode
          .trim()
          .toUpperCase()
          .replaceAll(RegExp(r'[\s\-]+'), '');
      final intM =
          s.internalMarks == null ? '' : s.internalMarks!.toStringAsFixed(2);
      final extM =
          s.externalMarks == null ? '' : s.externalMarks!.toStringAsFixed(2);
      final cr = s.credits.toStringAsFixed(2);
      final gr = s.grade.trim().toUpperCase();
      return '$code|$intM|$extM|$cr|$gr';
    }).toList()
      ..sort();
    return '$semKey::${rows.join(';')}';
  }

  SessionResultEntry copyWith({
    String? session,
    String? category,
    String? semester,
    double? sgpa,
    double? estimatedSgpa,
    List<SubjectGrade>? subjects,
    DateTime? fetchedAt,
  }) =>
      SessionResultEntry(
        session: session ?? this.session,
        category: category ?? this.category,
        semester: semester ?? this.semester,
        sgpa: sgpa ?? this.sgpa,
        estimatedSgpa: estimatedSgpa ?? this.estimatedSgpa,
        subjects: subjects ?? this.subjects,
        fetchedAt: fetchedAt ?? this.fetchedAt,
      );

  Map<String, dynamic> toJson() => {
        'session': session,
        'category': category,
        'semester': semester,
        if (sgpa != null) 'sgpa': sgpa,
        if (estimatedSgpa != null) 'estimatedSgpa': estimatedSgpa,
        'subjects': subjects.map((s) => s.toJson()).toList(),
        'fetchedAt': fetchedAt.toIso8601String(),
      };

  factory SessionResultEntry.fromJson(Map<String, dynamic> j) =>
      SessionResultEntry(
        session: j['session'] as String? ?? '',
        category: j['category'] as String? ?? 'Regular',
        semester: j['semester'] as String? ?? '',
        sgpa: (j['sgpa'] as num?)?.toDouble(),
        estimatedSgpa: (j['estimatedSgpa'] as num?)?.toDouble(),
        subjects: (j['subjects'] as List<dynamic>? ?? [])
            .map((e) => SubjectGrade.fromJson(e as Map<String, dynamic>))
            .toList(),
        fetchedAt: DateTime.tryParse(j['fetchedAt'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
      );
}

class SemesterResult {
  const SemesterResult({
    required this.semester,
    required this.session,
    required this.sgpa,
    required this.cgpa,
    required this.subjects,
    this.resultType = 'Regular',
  });

  final String semester;
  final String session;
  final double sgpa;
  final double cgpa;
  final String resultType;
  final List<SubjectGrade> subjects;

  double get totalCredits => subjects.fold(0.0, (sum, s) => sum + s.credits);

  Map<String, dynamic> toJson() => {
        'semester': semester,
        'session': session,
        'sgpa': sgpa,
        'cgpa': cgpa,
        'resultType': resultType,
        'subjects': subjects.map((s) => s.toJson()).toList(),
      };

  factory SemesterResult.fromJson(Map<String, dynamic> j) => SemesterResult(
        semester: j['semester'] as String? ?? '',
        session: j['session'] as String? ?? '',
        sgpa: (j['sgpa'] as num?)?.toDouble() ?? 0,
        cgpa: (j['cgpa'] as num?)?.toDouble() ?? 0,
        resultType: j['resultType'] as String? ?? 'Regular',
        subjects: (j['subjects'] as List<dynamic>? ?? [])
            .map((e) => SubjectGrade.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class ExamScheduleEntry {
  const ExamScheduleEntry({
    required this.subjectCode,
    required this.subjectName,
    required this.date, // yyyy-MM-dd
    required this.timeSlot,
    this.room = '',
    this.seatNo = '',
    this.category = 'Regular',
  });

  final String subjectCode;
  final String subjectName;
  final String date;
  final String timeSlot;
  final String room;
  final String seatNo;
  final String category;

  Map<String, dynamic> toJson() => {
        'subjectCode': subjectCode,
        'subjectName': subjectName,
        'date': date,
        'timeSlot': timeSlot,
        'room': room,
        'seatNo': seatNo,
        'category': category,
      };

  factory ExamScheduleEntry.fromJson(Map<String, dynamic> j) =>
      ExamScheduleEntry(
        subjectCode: j['subjectCode'] as String? ?? '',
        subjectName: j['subjectName'] as String? ?? '',
        date: j['date'] as String? ?? '',
        timeSlot: j['timeSlot'] as String? ?? '',
        room: j['room'] as String? ?? '',
        seatNo: j['seatNo'] as String? ?? '',
        category: j['category'] as String? ?? 'Regular',
      );
}

class CourseInfo {
  const CourseInfo({
    required this.courseCode,
    required this.courseName,
    required this.credits,
    this.faculty = '',
    this.section = '',
    this.category = 'Core',
    this.syllabusTopics = const [],
    this.coursePlanUrl = '',
  });

  final String courseCode;
  final String courseName;
  final double credits;
  final String faculty;
  final String section;
  final String category;
  final List<String> syllabusTopics;
  final String coursePlanUrl;

  Map<String, dynamic> toJson() => {
        'courseCode': courseCode,
        'courseName': courseName,
        'credits': credits,
        'faculty': faculty,
        'section': section,
        'category': category,
        'syllabusTopics': syllabusTopics,
        'coursePlanUrl': coursePlanUrl,
      };

  factory CourseInfo.fromJson(Map<String, dynamic> j) => CourseInfo(
        courseCode: j['courseCode'] as String? ?? '',
        courseName: j['courseName'] as String? ?? '',
        credits: (j['credits'] as num?)?.toDouble() ?? 0,
        faculty: j['faculty'] as String? ?? '',
        section: j['section'] as String? ?? '',
        category: j['category'] as String? ?? 'Core',
        syllabusTopics: (j['syllabusTopics'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toList(),
        coursePlanUrl: j['coursePlanUrl'] as String? ?? '',
      );
}

class FeeReceipt {
  const FeeReceipt({
    required this.receiptNo,
    required this.date,
    required this.amount,
    required this.head,
    this.mode = '',
    this.status = 'Paid',
    this.semester = '',
  });

  final String receiptNo;
  final String date;
  final double amount;
  final String head;
  final String mode;
  final String status;
  final String semester;

  Map<String, dynamic> toJson() => {
        'receiptNo': receiptNo,
        'date': date,
        'amount': amount,
        'head': head,
        'mode': mode,
        'status': status,
        'semester': semester,
      };

  factory FeeReceipt.fromJson(Map<String, dynamic> j) => FeeReceipt(
        receiptNo: j['receiptNo'] as String? ?? '',
        date: j['date'] as String? ?? '',
        amount: (j['amount'] as num?)?.toDouble() ?? 0,
        head: j['head'] as String? ?? '',
        mode: j['mode'] as String? ?? '',
        status: j['status'] as String? ?? 'Paid',
        semester: j['semester'] as String? ?? '',
      );
}

class FeeSummary {
  const FeeSummary({
    required this.totalDemand,
    required this.totalPaid,
    required this.balanceDue,
    required this.receipts,
    this.dueDate = '',
  });

  final double totalDemand;
  final double totalPaid;
  final double balanceDue;
  final String dueDate;
  final List<FeeReceipt> receipts;

  Map<String, dynamic> toJson() => {
        'totalDemand': totalDemand,
        'totalPaid': totalPaid,
        'balanceDue': balanceDue,
        'dueDate': dueDate,
        'receipts': receipts.map((r) => r.toJson()).toList(),
      };

  factory FeeSummary.fromJson(Map<String, dynamic> j) => FeeSummary(
        totalDemand: (j['totalDemand'] as num?)?.toDouble() ?? 0,
        totalPaid: (j['totalPaid'] as num?)?.toDouble() ?? 0,
        balanceDue: (j['balanceDue'] as num?)?.toDouble() ?? 0,
        dueDate: j['dueDate'] as String? ?? '',
        receipts: (j['receipts'] as List<dynamic>? ?? [])
            .map((e) => FeeReceipt.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}

class LeaveRecord {
  const LeaveRecord({
    required this.id,
    required this.type, // Duty Leave, Medical Leave, General Leave
    required this.fromDate,
    required this.toDate,
    required this.reason,
    required this.status, // Approved, Pending, Rejected
    this.lecturesCount = 0,
  });

  final String id;
  final String type;
  final String fromDate;
  final String toDate;
  final String reason;
  final String status;
  final int lecturesCount;

  Map<String, dynamic> toJson() => {
        'id': id,
        'type': type,
        'fromDate': fromDate,
        'toDate': toDate,
        'reason': reason,
        'status': status,
        'lecturesCount': lecturesCount,
      };

  factory LeaveRecord.fromJson(Map<String, dynamic> j) => LeaveRecord(
        id: j['id'] as String? ?? '',
        type: j['type'] as String? ?? '',
        fromDate: j['fromDate'] as String? ?? '',
        toDate: j['toDate'] as String? ?? '',
        reason: j['reason'] as String? ?? '',
        status: j['status'] as String? ?? '',
        lecturesCount: (j['lecturesCount'] as num?)?.toInt() ?? 0,
      );
}

class HostelInfo {
  const HostelInfo({
    this.isAllocated = false,
    this.hostelName = '',
    this.roomNo = '',
    this.block = '',
    this.seaterType = '',
    this.wardenName = '',
    this.wardenPhone = '',
    this.messName = '',
    this.messTimings = '',
  });

  final bool isAllocated;
  final String hostelName;
  final String roomNo;
  final String block;
  final String seaterType;
  final String wardenName;
  final String wardenPhone;
  final String messName;
  final String messTimings;

  Map<String, dynamic> toJson() => {
        'isAllocated': isAllocated,
        'hostelName': hostelName,
        'roomNo': roomNo,
        'block': block,
        'seaterType': seaterType,
        'wardenName': wardenName,
        'wardenPhone': wardenPhone,
        'messName': messName,
        'messTimings': messTimings,
      };

  factory HostelInfo.fromJson(Map<String, dynamic> j) => HostelInfo(
        isAllocated: j['isAllocated'] as bool? ?? false,
        hostelName: j['hostelName'] as String? ?? '',
        roomNo: j['roomNo'] as String? ?? '',
        block: j['block'] as String? ?? '',
        seaterType: j['seaterType'] as String? ?? '',
        wardenName: j['wardenName'] as String? ?? '',
        wardenPhone: j['wardenPhone'] as String? ?? '',
        messName: j['messName'] as String? ?? '',
        messTimings: j['messTimings'] as String? ?? '',
      );
}

class DayMessMenu {
  const DayMessMenu({
    required this.dayOfWeek,
    required this.breakfast,
    required this.lunch,
    required this.snacks,
    required this.dinner,
  });

  final String dayOfWeek;
  final String breakfast;
  final String lunch;
  final String snacks;
  final String dinner;

  Map<String, dynamic> toJson() => {
        'dayOfWeek': dayOfWeek,
        'breakfast': breakfast,
        'lunch': lunch,
        'snacks': snacks,
        'dinner': dinner,
      };

  factory DayMessMenu.fromJson(String day, Map<String, dynamic> j) =>
      DayMessMenu(
        dayOfWeek: day,
        breakfast: j['breakfast'] as String? ?? '',
        lunch: j['lunch'] as String? ?? '',
        snacks: j['snacks'] as String? ?? '',
        dinner: j['dinner'] as String? ?? '',
      );
}

class NoticeItem {
  const NoticeItem({
    required this.id,
    required this.title,
    required this.body,
    required this.date,
    required this.category, // Announcement, Important, Library
    this.sender = '',
    this.isRead = false,
  });

  final String id;
  final String title;
  final String body;
  final String date;
  final String category;
  final String sender;
  final bool isRead;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'date': date,
        'category': category,
        'sender': sender,
        'isRead': isRead,
      };

  factory NoticeItem.fromJson(Map<String, dynamic> j) => NoticeItem(
        id: j['id'] as String? ?? '',
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        date: j['date'] as String? ?? '',
        category: j['category'] as String? ?? 'Announcement',
        sender: j['sender'] as String? ?? '',
        isRead: j['isRead'] as bool? ?? false,
      );
}

class MoocCoordinator {
  const MoocCoordinator({
    required this.department,
    required this.coordinatorName,
    this.email = '',
    this.phone = '',
    this.platform = 'NPTEL / SWAYAM',
  });

  final String department;
  final String coordinatorName;
  final String email;
  final String phone;
  final String platform;

  Map<String, dynamic> toJson() => {
        'department': department,
        'coordinatorName': coordinatorName,
        'email': email,
        'phone': phone,
        'platform': platform,
      };

  factory MoocCoordinator.fromJson(Map<String, dynamic> j) => MoocCoordinator(
        department: j['department'] as String? ?? '',
        coordinatorName: j['coordinatorName'] as String? ?? '',
        email: j['email'] as String? ?? '',
        phone: j['phone'] as String? ?? '',
        platform: j['platform'] as String? ?? 'NPTEL / SWAYAM',
      );
}

/// Transient rotating barcode token returned by `/frmStudentHostelMessEntry.aspx/GetBarcode`
/// + `/Barcode.ashx`. Strictly memory-only; NEVER persist to SQLite or log files.
class MessBarcodeToken {
  const MessBarcodeToken({
    required this.code,
    required this.validSeconds,
    required this.sessionExpired,
    required this.fetchedAtUtc,
    required this.imageBytes,
  });

  final String code;
  final int validSeconds;
  final bool sessionExpired;
  final DateTime fetchedAtUtc;
  final Uint8List imageBytes;
}

/// Complete snapshot returned by a full portal sync.
class AcademicSnapshot {
  const AcademicSnapshot({
    required this.portalId,
    required this.fetchedAt,
    required this.profile,
    this.attendance = const [],
    this.lectures = const [],
    this.timetable = const [],
    this.marks = const [],
    this.results = const [],
    this.dateSheet = const [],
    this.courses = const [],
    this.feeSummary,
    this.leaves = const [],
    this.hostel,
    this.notices = const [],
    this.moocCoordinators = const [],
    this.syncWarnings = const [],
  });

  final String portalId;
  final DateTime fetchedAt;
  final StudentProfile profile;
  final List<SubjectAttendance> attendance;
  final List<LectureEntry> lectures;
  final List<TimetableSlot> timetable;
  final List<SubjectMarks> marks;
  final List<SemesterResult> results;
  final List<ExamScheduleEntry> dateSheet;
  final List<CourseInfo> courses;
  final FeeSummary? feeSummary;
  final List<LeaveRecord> leaves;
  final HostelInfo? hostel;
  final List<NoticeItem> notices;
  final List<MoocCoordinator> moocCoordinators;
  /// Non-fatal warnings recorded during a partial sync (not persisted in JSON).
  final List<String> syncWarnings;

  AcademicSnapshot copyWith({
    String? portalId,
    DateTime? fetchedAt,
    StudentProfile? profile,
    List<SubjectAttendance>? attendance,
    List<LectureEntry>? lectures,
    List<TimetableSlot>? timetable,
    List<SubjectMarks>? marks,
    List<SemesterResult>? results,
    List<ExamScheduleEntry>? dateSheet,
    List<CourseInfo>? courses,
    FeeSummary? feeSummary,
    List<LeaveRecord>? leaves,
    HostelInfo? hostel,
    List<NoticeItem>? notices,
    List<MoocCoordinator>? moocCoordinators,
    List<String>? syncWarnings,
  }) =>
      AcademicSnapshot(
        portalId: portalId ?? this.portalId,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        profile: profile ?? this.profile,
        attendance: attendance ?? this.attendance,
        lectures: lectures ?? this.lectures,
        timetable: timetable ?? this.timetable,
        marks: marks ?? this.marks,
        results: results ?? this.results,
        dateSheet: dateSheet ?? this.dateSheet,
        courses: courses ?? this.courses,
        feeSummary: feeSummary ?? this.feeSummary,
        leaves: leaves ?? this.leaves,
        hostel: hostel ?? this.hostel,
        notices: notices ?? this.notices,
        moocCoordinators: moocCoordinators ?? this.moocCoordinators,
        syncWarnings: syncWarnings ?? this.syncWarnings,
      );

  factory AcademicSnapshot.fromJson(
    Map<String, dynamic> j, {
    String fallbackPortalId = 'cuims_mohali',
  }) {
    final feeRaw = j['feeSummary'];
    final hostelRaw = j['hostel'];
    return AcademicSnapshot(
      portalId: j['portalId'] as String? ?? fallbackPortalId,
      fetchedAt:
          DateTime.tryParse(j['fetchedAt'] as String? ?? '') ?? DateTime.now(),
      profile: StudentProfile.fromJson(j['profile'] as Map<String, dynamic>),
      attendance: (j['attendance'] as List<dynamic>? ?? [])
          .map((e) => SubjectAttendance.fromJson(e as Map<String, dynamic>))
          .toList(),
      lectures: (j['lectures'] as List<dynamic>? ?? [])
          .map((e) => LectureEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      timetable: (j['timetable'] as List<dynamic>? ?? [])
          .map((e) => TimetableSlot.fromJson(e as Map<String, dynamic>))
          .toList(),
      marks: (j['marks'] as List<dynamic>? ?? [])
          .map((e) => SubjectMarks.fromJson(e as Map<String, dynamic>))
          .toList(),
      results: (j['results'] as List<dynamic>? ?? [])
          .map((e) => SemesterResult.fromJson(e as Map<String, dynamic>))
          .toList(),
      dateSheet: (j['dateSheet'] as List<dynamic>? ?? [])
          .map((e) => ExamScheduleEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      courses: (j['courses'] as List<dynamic>? ?? [])
          .map((e) => CourseInfo.fromJson(e as Map<String, dynamic>))
          .toList(),
      feeSummary: feeRaw is Map<String, dynamic>
          ? FeeSummary.fromJson(feeRaw)
          : null,
      leaves: (j['leaves'] as List<dynamic>? ?? [])
          .map((e) => LeaveRecord.fromJson(e as Map<String, dynamic>))
          .toList(),
      hostel: hostelRaw is Map<String, dynamic>
          ? HostelInfo.fromJson(hostelRaw)
          : null,
      notices: (j['notices'] as List<dynamic>? ?? [])
          .map((e) => NoticeItem.fromJson(e as Map<String, dynamic>))
          .toList(),
      moocCoordinators: (j['moocCoordinators'] as List<dynamic>? ?? [])
          .map((e) => MoocCoordinator.fromJson(e as Map<String, dynamic>))
          .toList(),
    );
  }

  double get overallAttendancePercentage {
    final totalDel = attendance.fold(0, (s, a) => s + a.delivered);
    if (totalDel == 0) return 100.0;
    final totalEff = attendance.fold(0, (s, a) => s + a.effectiveAttended);
    return (totalEff / totalDel) * 100.0;
  }

  double get latestCgpa => results.isEmpty ? 0.0 : results.last.cgpa;

  String toJsonString() => jsonEncode(toJson());

  Map<String, dynamic> toJson() => {
        'portalId': portalId,
        'fetchedAt': fetchedAt.toIso8601String(),
        'profile': profile.toJson(),
        'attendance': attendance.map((e) => e.toJson()).toList(),
        'lectures': lectures.map((e) => e.toJson()).toList(),
        'timetable': timetable.map((e) => e.toJson()).toList(),
        'marks': marks.map((e) => e.toJson()).toList(),
        'results': results.map((e) => e.toJson()).toList(),
        'dateSheet': dateSheet.map((e) => e.toJson()).toList(),
        'courses': courses.map((e) => e.toJson()).toList(),
        'feeSummary': feeSummary?.toJson(),
        'leaves': leaves.map((e) => e.toJson()).toList(),
        'hostel': hostel?.toJson(),
        'notices': notices.map((e) => e.toJson()).toList(),
        'moocCoordinators': moocCoordinators.map((e) => e.toJson()).toList(),
      };
}
