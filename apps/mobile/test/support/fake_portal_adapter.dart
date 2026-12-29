import 'dart:typed_data';
import 'package:portal_engine/portal_engine.dart';

import 'package:cu_pulse/features/dashboard/sync_diff_engine.dart';

/// Test-only synthetic sync diffs (moved out of production SyncDiffEngine).
List<SyncChangeItem> fakeDemoChanges(DateTime now) {
  final iso = now.subtract(const Duration(minutes: 24)).toIso8601String();
  return [
    SyncChangeItem(
      id: 'demo_marks_1',
      kind: SyncChangeKind.marksPosted,
      title: 'Marks Posted · Design & Analysis of Algorithms MST 1',
      subtitle: '17 / 20',
      maskedSubtitle: 'New score available',
      route: '/academics',
      createdAtIso: iso,
    ),
    SyncChangeItem(
      id: 'demo_att_1',
      kind: SyncChangeKind.attendancePresent,
      title: 'Database Systems · Marked Present',
      subtitle: 'Sample lecture synced',
      maskedSubtitle: 'Attendance updated',
      route: '/attendance',
      createdAtIso: iso,
    ),
  ];
}


/// Test-only fake [PortalAdapter] delivering realistic CU Mohali B.E. CSE fixtures.
class FakePortalAdapter implements PortalAdapter {
  FakePortalAdapter({PortalBundle? bundle})
      : bundle = bundle ?? PortalBundle.cuimsDefault();

  @override
  final PortalBundle bundle;
  bool _loggedIn = true;

  @override
  String get portalId => 'cuims_mohali';

  @override
  String get displayName => 'CU Demo Sandbox';

  @override
  String get baseUrl => 'https://students.cuchd.in';

  @override
  PortalCapabilities get capabilities => const PortalCapabilities(requiresCaptcha: false);

  @override
  Future<PortalResult<void>> login(
    PortalCredentials credentials, {
    CaptchaSolver? captchaSolver,
  }) async {
    _loggedIn = true;
    return const PortalOk(null);
  }

  @override
  Future<bool> hasValidSession() async => _loggedIn;

  @override
  Future<void> logout() async {
    _loggedIn = false;
  }

  static final StudentProfile _profile = const StudentProfile(
    uid: '23BCS10482',
    name: 'Aarav Sharma',
    rollNo: '23BCS10482',
    registrationNo: 'CU/23/CSE/4821',
    program: 'B.E. Computer Science & Engineering',
    branch: 'CSE (Hons. — AI & Cloud)',
    section: '23BCS-704-A',
    semester: '6',
    batch: '2023–2027',
    email: '23bcs10482@cuchd.in',
    phone: '+91 98765 43210',
    dateOfBirth: '14-Aug-2005',
    bloodGroup: 'O+',
    address: 'Sector 22, Chandigarh, 160022',
    mentorName: 'Dr. Harpreet Kaur',
    mentorEmail: 'harpreet.cse@cumail.in',
    mentorPhone: '+91 98150 22341',
    mentorCabin: 'Block C2 · Room 408',
    validUpto: 'Jul 2027',
  );

  static final List<SubjectAttendance> _attendance = const [
    SubjectAttendance(
      subjectCode: '23CSH-312',
      subjectName: 'Operating Systems',
      delivered: 36,
      attended: 25,
      dutyLeave: 1,
      teacherName: 'Dr. Rajeev Verma',
      type: 'L',
      credits: 4,
      lastMarkedDate: '2026-12-26',
    ),
    SubjectAttendance(
      subjectCode: '23CSH-314',
      subjectName: 'Database Management Systems',
      delivered: 34,
      attended: 29,
      dutyLeave: 2,
      teacherName: 'Prof. Simranjit Gill',
      type: 'L',
      credits: 4,
      lastMarkedDate: '2026-12-26',
    ),
    SubjectAttendance(
      subjectCode: '23CSH-316',
      subjectName: 'Computer Networks',
      delivered: 32,
      attended: 21,
      medicalLeave: 1,
      teacherName: 'Dr. Amitabh Singh',
      type: 'L',
      credits: 3,
      lastMarkedDate: '2026-12-24',
    ),
    SubjectAttendance(
      subjectCode: '23CST-318',
      subjectName: 'Design & Analysis of Algorithms',
      delivered: 38,
      attended: 34,
      teacherName: 'Prof. Neha Kapoor',
      type: 'L',
      credits: 4,
      lastMarkedDate: '2026-12-26',
    ),
    SubjectAttendance(
      subjectCode: '23CSP-312',
      subjectName: 'Operating Systems Lab',
      delivered: 18,
      attended: 17,
      teacherName: 'Er. Vikramjit Sandhu',
      type: 'P',
      credits: 1.5,
      lastMarkedDate: '2026-12-25',
    ),
    SubjectAttendance(
      subjectCode: '23CSP-314',
      subjectName: 'DBMS Lab',
      delivered: 16,
      attended: 12,
      teacherName: 'Prof. Simranjit Gill',
      type: 'P',
      credits: 1.5,
      lastMarkedDate: '2026-12-23',
    ),
    SubjectAttendance(
      subjectCode: '23TDP-301',
      subjectName: 'Soft Skills & Aptitude',
      delivered: 22,
      attended: 16,
      dutyLeave: 1,
      teacherName: 'Ms. Priya Malhotra',
      type: 'T',
      credits: 2,
      lastMarkedDate: '2026-12-25',
    ),
  ];

  static List<LectureEntry> _buildLectures() {
    final entries = <LectureEntry>[];
    final statuses = [
      LectureStatus.present,
      LectureStatus.present,
      LectureStatus.absent,
      LectureStatus.present,
      LectureStatus.dutyLeave,
      LectureStatus.present,
      LectureStatus.present,
      LectureStatus.absent,
      LectureStatus.medicalLeave,
      LectureStatus.present,
    ];
    for (final s in _attendance) {
      for (var i = 0; i < 16; i++) {
        final dayOffset = i * 2 + (s.subjectCode.hashCode % 2);
        final dt = DateTime.now().subtract(Duration(days: dayOffset));
        final iso =
            '${dt.year.toString().padLeft(4, '0')}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
        final st = i < 4 && s.percentage < 75
            ? LectureStatus.absent
            : statuses[(i + s.subjectCode.hashCode.abs()) % statuses.length];
        entries.add(LectureEntry(
          subjectCode: s.subjectCode,
          date: iso,
          timeSlot: i.isEven ? '09:30 - 10:20' : '11:20 - 12:10',
          status: st,
          topic: 'Unit ${(i % 3) + 1} · Core Concepts & Practice',
          teacherName: s.teacherName,
          room: 'B1-${301 + (s.subjectCode.hashCode.abs() % 12)}',
          type: s.type,
        ));
      }
    }
    return entries;
  }

  static final List<TimetableSlot> _timetable = const [
    // Mon
    TimetableSlot(dayOfWeek: 'Mon', startTime: '09:30', endTime: '10:20', subjectCode: '23CSH-312', subjectName: 'Operating Systems', room: 'B1-304', teacherName: 'Dr. Rajeev Verma', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Mon', startTime: '10:20', endTime: '11:10', subjectCode: '23CST-318', subjectName: 'Design & Analysis of Algorithms', room: 'B1-304', teacherName: 'Prof. Neha Kapoor', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Mon', startTime: '11:20', endTime: '12:10', subjectCode: '23CSH-316', subjectName: 'Computer Networks', room: 'B1-211', teacherName: 'Dr. Amitabh Singh', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Mon', startTime: '13:30', endTime: '15:10', subjectCode: '23CSP-312', subjectName: 'Operating Systems Lab', room: 'C3-Lab2', teacherName: 'Er. Vikramjit Sandhu', group: 'G1', sessionType: 'P'),
    // Tue
    TimetableSlot(dayOfWeek: 'Tue', startTime: '09:30', endTime: '10:20', subjectCode: '23CSH-314', subjectName: 'Database Management Systems', room: 'B1-304', teacherName: 'Prof. Simranjit Gill', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Tue', startTime: '10:20', endTime: '11:10', subjectCode: '23CSH-312', subjectName: 'Operating Systems', room: 'B1-304', teacherName: 'Dr. Rajeev Verma', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Tue', startTime: '12:10', endTime: '13:00', subjectCode: '23TDP-301', subjectName: 'Soft Skills & Aptitude', room: 'D4-105', teacherName: 'Ms. Priya Malhotra', group: 'G1', sessionType: 'T'),
    TimetableSlot(dayOfWeek: 'Tue', startTime: '14:20', endTime: '16:00', subjectCode: '23CSP-314', subjectName: 'DBMS Lab', room: 'C3-Lab5', teacherName: 'Prof. Simranjit Gill', group: 'G1', sessionType: 'P'),
    // Wed
    TimetableSlot(dayOfWeek: 'Wed', startTime: '09:30', endTime: '10:20', subjectCode: '23CST-318', subjectName: 'Design & Analysis of Algorithms', room: 'B1-304', teacherName: 'Prof. Neha Kapoor', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Wed', startTime: '10:20', endTime: '11:10', subjectCode: '23CSH-316', subjectName: 'Computer Networks', room: 'B1-211', teacherName: 'Dr. Amitabh Singh', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Wed', startTime: '11:20', endTime: '12:10', subjectCode: '23CSH-314', subjectName: 'Database Management Systems', room: 'B1-304', teacherName: 'Prof. Simranjit Gill', group: 'G1', sessionType: 'L'),
    // Thu
    TimetableSlot(dayOfWeek: 'Thu', startTime: '09:30', endTime: '10:20', subjectCode: '23CSH-312', subjectName: 'Operating Systems', room: 'B1-304', teacherName: 'Dr. Rajeev Verma', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Thu', startTime: '10:20', endTime: '11:10', subjectCode: '23CSH-314', subjectName: 'Database Management Systems', room: 'B1-304', teacherName: 'Prof. Simranjit Gill', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Thu', startTime: '13:30', endTime: '14:20', subjectCode: '23TDP-301', subjectName: 'Soft Skills & Aptitude', room: 'D4-105', teacherName: 'Ms. Priya Malhotra', group: 'G1', sessionType: 'T'),
    TimetableSlot(dayOfWeek: 'Thu', startTime: '14:20', endTime: '15:10', subjectCode: '23CST-318', subjectName: 'Design & Analysis of Algorithms', room: 'B1-304', teacherName: 'Prof. Neha Kapoor', group: 'G1', sessionType: 'L'),
    // Fri
    TimetableSlot(dayOfWeek: 'Fri', startTime: '09:30', endTime: '10:20', subjectCode: '23CSH-316', subjectName: 'Computer Networks', room: 'B1-211', teacherName: 'Dr. Amitabh Singh', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Fri', startTime: '10:20', endTime: '11:10', subjectCode: '23CST-318', subjectName: 'Design & Analysis of Algorithms', room: 'B1-304', teacherName: 'Prof. Neha Kapoor', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Fri', startTime: '11:20', endTime: '12:10', subjectCode: '23CSH-312', subjectName: 'Operating Systems', room: 'B1-304', teacherName: 'Dr. Rajeev Verma', group: 'G1', sessionType: 'L'),
    // Sat
    TimetableSlot(dayOfWeek: 'Sat', startTime: '10:20', endTime: '11:10', subjectCode: '23CSH-314', subjectName: 'Database Management Systems', room: 'B1-304', teacherName: 'Prof. Simranjit Gill', group: 'G1', sessionType: 'L'),
    TimetableSlot(dayOfWeek: 'Sat', startTime: '11:20', endTime: '12:10', subjectCode: '23CSH-316', subjectName: 'Computer Networks', room: 'B1-211', teacherName: 'Dr. Amitabh Singh', group: 'G1', sessionType: 'L'),
    // Sun (empty weekend by default, unless workshop)
  ];

  static final List<SubjectMarks> _marks = const [
    SubjectMarks(
      subjectCode: '23CSH-312',
      subjectName: 'Operating Systems',
      semester: '6',
      components: [
        MarkComponent(title: 'MST 1', obtained: 16.5, maxMarks: 20, weightage: 20),
        MarkComponent(title: 'Assignment 1', obtained: 9, maxMarks: 10, weightage: 10),
        MarkComponent(title: 'Surprise Quiz', obtained: 10, maxMarks: 12, weightage: 12),
      ],
    ),
    SubjectMarks(
      subjectCode: '23CSH-314',
      subjectName: 'Database Management Systems',
      semester: '6',
      components: [
        MarkComponent(title: 'MST 1', obtained: 18.5, maxMarks: 20, weightage: 20),
        MarkComponent(title: 'Assignment 1', obtained: 10, maxMarks: 10, weightage: 10),
        MarkComponent(title: 'Surprise Quiz', obtained: 11, maxMarks: 12, weightage: 12),
      ],
    ),
    SubjectMarks(
      subjectCode: '23CSH-316',
      subjectName: 'Computer Networks',
      semester: '6',
      components: [
        MarkComponent(title: 'MST 1', obtained: 14.0, maxMarks: 20, weightage: 20),
        MarkComponent(title: 'Assignment 1', obtained: 8, maxMarks: 10, weightage: 10),
        MarkComponent(title: 'Surprise Quiz', obtained: 9, maxMarks: 12, weightage: 12),
      ],
    ),
    SubjectMarks(
      subjectCode: '23CST-318',
      subjectName: 'Design & Analysis of Algorithms',
      semester: '6',
      components: [
        MarkComponent(title: 'MST 1', obtained: 19.0, maxMarks: 20, weightage: 20),
        MarkComponent(title: 'Assignment 1', obtained: 9.5, maxMarks: 10, weightage: 10),
        MarkComponent(title: 'Surprise Quiz', obtained: 11.5, maxMarks: 12, weightage: 12),
      ],
    ),
  ];

  static final List<SemesterResult> _results = const [
    SemesterResult(
      semester: 'Sem 1',
      session: 'Jul–Dec 2023',
      sgpa: 8.12,
      cgpa: 8.12,
      subjects: [
        SubjectGrade(subjectCode: '23CSH-101', subjectName: 'Programming in C', credits: 4, grade: 'A'),
        SubjectGrade(subjectCode: '23SMT-102', subjectName: 'Engineering Mathematics I', credits: 4, grade: 'B+'),
        SubjectGrade(subjectCode: '23SPH-103', subjectName: 'Quantum Physics', credits: 4, grade: 'A+'),
        SubjectGrade(subjectCode: '23ELH-104', subjectName: 'Basic Electrical Engg.', credits: 4, grade: 'A'),
      ],
    ),
    SemesterResult(
      semester: 'Sem 2',
      session: 'Jan–Jun 2024',
      sgpa: 8.48,
      cgpa: 8.30,
      subjects: [
        SubjectGrade(subjectCode: '23CSH-121', subjectName: 'Object-Oriented Programming', credits: 4, grade: 'A+'),
        SubjectGrade(subjectCode: '23SMT-122', subjectName: 'Engineering Mathematics II', credits: 4, grade: 'A'),
        SubjectGrade(subjectCode: '23ECH-123', subjectName: 'Digital Electronics', credits: 4, grade: 'A'),
        SubjectGrade(subjectCode: '23UCH-124', subjectName: 'Communication Skills', credits: 2, grade: 'O'),
      ],
    ),
    SemesterResult(
      semester: 'Sem 3',
      session: 'Jul–Dec 2024',
      sgpa: 8.65,
      cgpa: 8.42,
      subjects: [
        SubjectGrade(subjectCode: '23CSH-201', subjectName: 'Data Structures', credits: 4, grade: 'O'),
        SubjectGrade(subjectCode: '23CSH-202', subjectName: 'Computer Organization', credits: 4, grade: 'A'),
        SubjectGrade(subjectCode: '23CST-203', subjectName: 'Discrete Mathematics', credits: 4, grade: 'B+'),
        SubjectGrade(subjectCode: '23CSH-204', subjectName: 'Python Programming', credits: 3, grade: 'A+'),
      ],
    ),
    SemesterResult(
      semester: 'Sem 4',
      session: 'Jan–Jun 2025',
      sgpa: 8.88,
      cgpa: 8.54,
      subjects: [
        SubjectGrade(subjectCode: '23CSH-221', subjectName: 'Java & Spring Foundations', credits: 4, grade: 'A+'),
        SubjectGrade(subjectCode: '23CST-222', subjectName: 'Probability & Statistics', credits: 4, grade: 'A'),
        SubjectGrade(subjectCode: '23CSH-223', subjectName: 'Software Engineering', credits: 3, grade: 'O'),
        SubjectGrade(subjectCode: '23CSH-224', subjectName: 'Theory of Computation', credits: 4, grade: 'A'),
      ],
    ),
    SemesterResult(
      semester: 'Sem 5',
      session: 'Jul–Dec 2025',
      sgpa: 9.05,
      cgpa: 8.64,
      subjects: [
        SubjectGrade(subjectCode: '23CSH-301', subjectName: 'Machine Learning', credits: 4, grade: 'O'),
        SubjectGrade(subjectCode: '23CSH-302', subjectName: 'Compiler Design', credits: 4, grade: 'A+'),
        SubjectGrade(subjectCode: '23CSH-303', subjectName: 'Cloud Architecture', credits: 4, grade: 'A+'),
        SubjectGrade(subjectCode: '23CST-304', subjectName: 'Distributed Systems', credits: 3, grade: 'A'),
      ],
    ),
  ];

  static final List<ExamScheduleEntry> _dateSheet = const [
    ExamScheduleEntry(subjectCode: '23CSH-312', subjectName: 'Operating Systems', date: '2027-02-22', timeSlot: '09:30 AM - 11:00 AM', room: 'B1-304', seatNo: 'A-18', category: 'MST 1'),
    ExamScheduleEntry(subjectCode: '23CSH-314', subjectName: 'Database Management Systems', date: '2027-02-23', timeSlot: '09:30 AM - 11:00 AM', room: 'B1-210', seatNo: 'B-09', category: 'MST 1'),
    ExamScheduleEntry(subjectCode: '23CSH-316', subjectName: 'Computer Networks', date: '2027-02-25', timeSlot: '09:30 AM - 11:00 AM', room: 'B2-104', seatNo: 'C-12', category: 'MST 1'),
    ExamScheduleEntry(subjectCode: '23CST-318', subjectName: 'Design & Analysis of Algorithms', date: '2027-02-26', timeSlot: '09:30 AM - 11:00 AM', room: 'B1-308', seatNo: 'A-04', category: 'MST 1'),
  ];

  static final List<CourseInfo> _courses = const [
    CourseInfo(
      courseCode: '23CSH-312',
      courseName: 'Operating Systems',
      credits: 4,
      faculty: 'Dr. Rajeev Verma',
      section: '23BCS-704-A',
      syllabusTopics: ['Processes & Threads', 'CPU Scheduling', 'Deadlocks', 'Virtual Memory & Paging', 'File Systems'],
    ),
    CourseInfo(
      courseCode: '23CSH-314',
      courseName: 'Database Management Systems',
      credits: 4,
      faculty: 'Prof. Simranjit Gill',
      section: '23BCS-704-A',
      syllabusTopics: ['ER Modeling', 'SQL & Relational Algebra', 'Normalization (1NF–BCNF)', 'Transactions & ACID', 'Indexing & B+ Trees'],
    ),
    CourseInfo(
      courseCode: '23CSH-316',
      courseName: 'Computer Networks',
      credits: 3,
      faculty: 'Dr. Amitabh Singh',
      section: '23BCS-704-A',
      syllabusTopics: ['OSI & TCP/IP', 'Error Detection & MAC', 'Routing Algorithms', 'TCP Congestion Control', 'DNS, HTTP/3 & TLS'],
    ),
    CourseInfo(
      courseCode: '23CST-318',
      courseName: 'Design & Analysis of Algorithms',
      credits: 4,
      faculty: 'Prof. Neha Kapoor',
      section: '23BCS-704-A',
      syllabusTopics: ['Asymptotics & Recurrences', 'Divide & Conquer', 'Greedy Algorithms', 'Dynamic Programming', 'NP-Completeness'],
    ),
    CourseInfo(
      courseCode: '23CSP-312',
      courseName: 'Operating Systems Lab',
      credits: 1.5,
      faculty: 'Er. Vikramjit Sandhu',
      section: '23BCS-704-A',
      category: 'Lab',
      syllabusTopics: ['Shell Scripting', 'fork/exec & IPC', 'POSIX Threads', 'Page Replacement Sim'],
    ),
    CourseInfo(
      courseCode: '23CSP-314',
      courseName: 'DBMS Lab',
      credits: 1.5,
      faculty: 'Prof. Simranjit Gill',
      section: '23BCS-704-A',
      category: 'Lab',
      syllabusTopics: ['DDL/DML Queries', 'Joins & Subqueries', 'PL/SQL Triggers', 'MongoDB Basics'],
    ),
  ];

  static final FeeSummary _fees = const FeeSummary(
    totalDemand: 245000,
    totalPaid: 245000,
    balanceDue: 0,
    dueDate: 'Paid in full',
    receipts: [
      FeeReceipt(receiptNo: 'CU-REC-26-88412', date: '2026-07-18', amount: 112500, head: 'Tuition Fee — Sem 6', mode: 'UPI', status: 'Paid', semester: 'Sem 6'),
      FeeReceipt(receiptNo: 'CU-REC-26-88490', date: '2026-07-19', amount: 10000, head: 'Examination & Activity Fee', mode: 'Net Banking', status: 'Paid', semester: 'Sem 6'),
      FeeReceipt(receiptNo: 'CU-REC-26-88501', date: '2026-07-21', amount: 122500, head: 'Hostel & Mess Fee — Annual', mode: 'UPI', status: 'Paid', semester: 'Sem 5–6'),
    ],
  );

  static final List<LeaveRecord> _leaves = const [
    LeaveRecord(id: 'DL-101', type: 'Duty Leave', fromDate: '2026-11-12', toDate: '2026-11-13', reason: 'Smart India Hackathon Internal Round', status: 'Approved', lecturesCount: 6),
    LeaveRecord(id: 'ML-204', type: 'Medical Leave', fromDate: '2026-10-03', toDate: '2026-10-04', reason: 'Viral Fever (Health Centre Slip)', status: 'Approved', lecturesCount: 5),
    LeaveRecord(id: 'DL-118', type: 'Duty Leave', fromDate: '2026-12-19', toDate: '2026-12-19', reason: 'Google Developer Group Tech Workshop', status: 'Pending', lecturesCount: 3),
  ];

  static const HostelInfo _hostel = HostelInfo(
    isAllocated: true,
    hostelName: 'Zakir Boys Hostel — B',
    roomNo: 'B-412',
    block: 'Zakir-B',
    seaterType: '3-Seater AC',
    wardenName: 'Mr. Kuldeep Singh',
    wardenPhone: '+91 98760 11223',
    messName: 'Zakir-B Central Mess',
    messTimings: 'Breakfast 7:30–9:00 · Lunch 12:30–2:00 · Snacks 5:00–6:00 · Dinner 7:30–9:00',
  );

  static final List<NoticeItem> _notices = const [
    NoticeItem(id: 'n1', title: 'MST 1 Seating Plan Published', body: 'Check the Exam Date Sheet tab for updated hall numbers and seat assignments.', date: '2026-12-26', category: 'Important', sender: 'Controller of Examinations'),
    NoticeItem(id: 'n2', title: 'Library Book Return Reminder', body: 'Please return "Operating System Concepts (Silberschatz)" before 05 Jan 2027 to avoid late fees.', date: '2026-12-24', category: 'Library', sender: 'Central Library C2'),
    NoticeItem(id: 'n3', title: 'Annual TechFest HackCU Registrations Open', body: 'Form teams of up to 4 students. Shortlisted teams are eligible for Duty Leave during the event.', date: '2026-12-22', category: 'Announcement', sender: 'Department of CSE'),
  ];

  static final List<MoocCoordinator> _moocs = const [
    MoocCoordinator(department: 'CSE (Core & AI)', coordinatorName: 'Dr. Manpreet Kaur', email: 'manpreet.mooc@cumail.in', phone: '+91 98140 55410', platform: 'NPTEL / SWAYAM'),
    MoocCoordinator(department: 'CSE (Cloud & DevOps)', coordinatorName: 'Prof. Rohit Sharma', email: 'rohit.mooc@cumail.in', phone: '+91 98140 55419', platform: 'Coursera / NPTEL'),
    MoocCoordinator(department: 'Open Electives', coordinatorName: 'Dr. Anjali Mehta', email: 'anjali.oe@cumail.in', phone: '+91 98140 55422', platform: 'SWAYAM'),
  ];

  @override
  Future<PortalResult<StudentProfile>> fetchProfile() async => PortalOk(_profile);

  @override
  Future<PortalResult<List<SubjectAttendance>>> fetchAttendance() async =>
      PortalOk(_attendance);

  @override
  Future<PortalResult<List<LectureEntry>>> fetchFullAttendanceReport() async =>
      PortalOk(_buildLectures());

  @override
  Future<PortalResult<List<LectureEntry>>> fetchSubjectLectures(
    SubjectAttendance subject,
  ) async =>
      PortalOk(
        _buildLectures()
            .where((l) => l.subjectCode == subject.subjectCode)
            .toList(),
      );

  @override
  Future<PortalResult<List<TimetableSlot>>> fetchTimetable() async =>
      PortalOk(_timetable);

  @override
  Future<PortalResult<List<SubjectMarks>>> fetchMarks() async => PortalOk(_marks);

  @override
  Future<PortalResult<List<SemesterResult>>> fetchResults() async =>
      PortalOk(_results);

  @override
  Future<PortalResult<List<ExamScheduleEntry>>> fetchDateSheet({
    String category = 'Regular',
  }) async =>
      PortalOk(_dateSheet);

  @override
  Future<PortalResult<List<CourseInfo>>> fetchCourses() async =>
      PortalOk(_courses);

  @override
  Future<PortalResult<FeeSummary>> fetchFeeStatements() async => PortalOk(_fees);

  @override
  Future<PortalResult<List<LeaveRecord>>> fetchLeaves() async =>
      PortalOk(_leaves);

  @override
  Future<PortalResult<HostelInfo>> fetchHostelDetails() async =>
      const PortalOk(_hostel);

  @override
  Future<PortalResult<List<NoticeItem>>> fetchNotices() async =>
      PortalOk(_notices);

  @override
  Future<PortalResult<List<MoocCoordinator>>> fetchMoocCoordinators() async =>
      PortalOk(_moocs);

  @override
  Future<PortalResult<MessBarcodeToken>> fetchMessBarcode() async {
    final now = DateTime.now().toUtc();
    return PortalOk(
      MessBarcodeToken(
        code: 'DEMO-${now.millisecondsSinceEpoch % 1000000}',
        validSeconds: 12,
        sessionExpired: false,
        fetchedAtUtc: now,
        imageBytes: Uint8List(0),
      ),
    );
  }

  @override
  Future<PortalResult<AcademicSnapshot>> fetchFullSnapshot({
    AcademicSnapshot? previousSnapshot,
    SyncProgressCallback? onProgress,
  }) async {
    onProgress?.call('Loading CU demo profile...', 1, 3);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    onProgress?.call('Loading attendance & timetable...', 2, 3);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    onProgress?.call('Preparing analytics...', 3, 3);
    return PortalOk(
      AcademicSnapshot(
        portalId: portalId,
        fetchedAt: DateTime.now(),
        profile: _profile,
        attendance: _attendance,
        lectures: _buildLectures(),
        timetable: _timetable,
        marks: _marks,
        results: _results,
        dateSheet: _dateSheet,
        courses: _courses,
        feeSummary: _fees,
        leaves: _leaves,
        hostel: _hostel,
        notices: _notices,
        moocCoordinators: _moocs,
      ),
    );
  }
}
