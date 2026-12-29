class PlannerTask {
  const PlannerTask({
    required this.id,
    required this.title,
    required this.kind, // Homework, Assignment, ExamPrep, Note
    this.details = '',
    this.subjectCode = '',
    this.dueDateIso,
    this.isCompleted = false,
    required this.createdAtIso,
  });

  final String id;
  final String title;
  final String kind;
  final String details;
  final String subjectCode;
  final String? dueDateIso;
  final bool isCompleted;
  final String createdAtIso;

  PlannerTask copyWith({
    String? title,
    String? kind,
    String? details,
    String? subjectCode,
    String? dueDateIso,
    bool? isCompleted,
  }) =>
      PlannerTask(
        id: id,
        title: title ?? this.title,
        kind: kind ?? this.kind,
        details: details ?? this.details,
        subjectCode: subjectCode ?? this.subjectCode,
        dueDateIso: dueDateIso ?? this.dueDateIso,
        isCompleted: isCompleted ?? this.isCompleted,
        createdAtIso: createdAtIso,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'kind': kind,
        'details': details,
        'subjectCode': subjectCode,
        'dueDateIso': dueDateIso,
        'isCompleted': isCompleted,
        'createdAtIso': createdAtIso,
      };

  factory PlannerTask.fromJson(Map<String, dynamic> j) => PlannerTask(
        id: j['id'] as String? ?? '',
        title: j['title'] as String? ?? '',
        kind: j['kind'] as String? ?? 'Homework',
        details: j['details'] as String? ?? '',
        subjectCode: j['subjectCode'] as String? ?? '',
        dueDateIso: j['dueDateIso'] as String?,
        isCompleted: j['isCompleted'] as bool? ?? false,
        createdAtIso: j['createdAtIso'] as String? ?? DateTime.now().toIso8601String(),
      );
}

class ChangeAlert {
  const ChangeAlert({
    required this.id,
    required this.category, // Attendance, Marks, Timetable, Result, Notice
    required this.title,
    required this.body,
    required this.createdAtIso,
    this.isRead = false,
  });

  final String id;
  final String category;
  final String title;
  final String body;
  final String createdAtIso;
  final bool isRead;
}

enum AppThemeChoice { system, light, dark, amoled }

class AppPreferences {
  const AppPreferences({
    this.targetAttendance = 75.0,
    this.themeChoice = AppThemeChoice.system,
    this.hideCgpa = false,
    this.biometricLockEnabled = false,
    this.classReminderMinutes = 10,
    this.classRemindersEnabled = true,
    this.backgroundSyncHours = 6,
    this.hiddenSubjectCodes = const {},
    this.attendanceSort = 'lowest', // lowest, highest, alpha
    this.remoteBundleUrl = '',
    this.portalId = 'cuims_mohali',
    this.autoSolveCaptcha = true,
    this.use24HourTime = false,
    this.classNotes = const {},
    this.subjectGoals = const {},
    this.messMaxBrightness = true,
    this.lastSyncChangesJson = const [],
    this.lastSyncChangesAtIso = '',
    this.cachedMessMenuJson,
    this.messMenuFetchedAtIso = '',
    this.cachedCampusContactsJson,
    this.campusContactsFetchedAtIso = '',
    this.stayMode = '',
    this.examRemindersEnabled = true,
    this.marksAlertsEnabled = true,
    this.attendanceWarningsEnabled = true,
    this.noticesFeeAlertsEnabled = true,
    this.alertedLowAttendanceSubjects = const {},
    this.alertedNoticeIds = const {},
    this.lastAlertedBalanceDue = 0.0,
    this.hasEstablishedAlertBaseline = false,
  });

  final double targetAttendance;
  final AppThemeChoice themeChoice;
  final bool hideCgpa;
  final bool biometricLockEnabled;
  final int classReminderMinutes;
  final bool classRemindersEnabled;
  final int backgroundSyncHours;
  final Set<String> hiddenSubjectCodes;
  final String attendanceSort;
  final String remoteBundleUrl;
  final String portalId;
  final bool autoSolveCaptcha;
  final bool use24HourTime;
  final Map<String, String> classNotes;
  final Map<String, int> subjectGoals;
  final bool messMaxBrightness;
  /// Up to 5 lightweight serialized sync diff items for the Home "What Changed" feed.
  final List<Map<String, dynamic>> lastSyncChangesJson;
  /// ISO-8601 timestamp of the sync that produced [lastSyncChangesJson].
  final String lastSyncChangesAtIso;
  /// Cached remote/bundled weekly mess menu JSON (anonymous, zero PII).
  final Map<String, dynamic>? cachedMessMenuJson;
  /// ISO-8601 timestamp of the last successful remote mess menu fetch.
  final String messMenuFetchedAtIso;
  /// Cached remote/bundled campus contacts directory JSON (anonymous, zero PII).
  final Map<String, dynamic>? cachedCampusContactsJson;
  /// ISO-8601 timestamp of the last successful remote campus contacts fetch.
  final String campusContactsFetchedAtIso;
  /// Valid values: `''` (unset / hostel-enabled), `'boys'`, `'girls'`, `'dayScholar'`.
  final String stayMode;
  final bool examRemindersEnabled;
  final bool marksAlertsEnabled;
  final bool attendanceWarningsEnabled;
  final bool noticesFeeAlertsEnabled;
  /// Normalized course codes already alerted while below goal / 0 safe bunks.
  final Set<String> alertedLowAttendanceSubjects;
  /// Notice IDs already alerted so repeated syncs never re-notify.
  final Set<String> alertedNoticeIds;
  /// Last balance-due amount that triggered a fee alert (resets to 0 when paid).
  final double lastAlertedBalanceDue;
  /// Guards against firing diff-based alerts on the very first sync after login/reset.
  final bool hasEstablishedAlertBaseline;

  bool get isDayScholar => stayMode == 'dayScholar';

  AppPreferences copyWith({
    double? targetAttendance,
    AppThemeChoice? themeChoice,
    bool? hideCgpa,
    bool? biometricLockEnabled,
    int? classReminderMinutes,
    bool? classRemindersEnabled,
    int? backgroundSyncHours,
    Set<String>? hiddenSubjectCodes,
    String? attendanceSort,
    String? remoteBundleUrl,
    String? portalId,
    bool? autoSolveCaptcha,
    bool? use24HourTime,
    Map<String, String>? classNotes,
    Map<String, int>? subjectGoals,
    bool? messMaxBrightness,
    List<Map<String, dynamic>>? lastSyncChangesJson,
    String? lastSyncChangesAtIso,
    Map<String, dynamic>? cachedMessMenuJson,
    bool clearCachedMessMenu = false,
    String? messMenuFetchedAtIso,
    Map<String, dynamic>? cachedCampusContactsJson,
    bool clearCachedCampusContacts = false,
    String? campusContactsFetchedAtIso,
    String? stayMode,
    bool? examRemindersEnabled,
    bool? marksAlertsEnabled,
    bool? attendanceWarningsEnabled,
    bool? noticesFeeAlertsEnabled,
    Set<String>? alertedLowAttendanceSubjects,
    Set<String>? alertedNoticeIds,
    double? lastAlertedBalanceDue,
    bool? hasEstablishedAlertBaseline,
  }) =>
      AppPreferences(
        targetAttendance: targetAttendance ?? this.targetAttendance,
        themeChoice: themeChoice ?? this.themeChoice,
        hideCgpa: hideCgpa ?? this.hideCgpa,
        biometricLockEnabled: biometricLockEnabled ?? this.biometricLockEnabled,
        classReminderMinutes: classReminderMinutes ?? this.classReminderMinutes,
        classRemindersEnabled:
            classRemindersEnabled ?? this.classRemindersEnabled,
        backgroundSyncHours: backgroundSyncHours ?? this.backgroundSyncHours,
        hiddenSubjectCodes: hiddenSubjectCodes ?? this.hiddenSubjectCodes,
        attendanceSort: attendanceSort ?? this.attendanceSort,
        remoteBundleUrl: remoteBundleUrl ?? this.remoteBundleUrl,
        portalId: portalId ?? this.portalId,
        autoSolveCaptcha: autoSolveCaptcha ?? this.autoSolveCaptcha,
        use24HourTime: use24HourTime ?? this.use24HourTime,
        classNotes: classNotes ?? this.classNotes,
        subjectGoals: subjectGoals ?? this.subjectGoals,
        messMaxBrightness: messMaxBrightness ?? this.messMaxBrightness,
        lastSyncChangesJson: lastSyncChangesJson ?? this.lastSyncChangesJson,
        lastSyncChangesAtIso: lastSyncChangesAtIso ?? this.lastSyncChangesAtIso,
        cachedMessMenuJson: clearCachedMessMenu
            ? null
            : (cachedMessMenuJson ?? this.cachedMessMenuJson),
        messMenuFetchedAtIso: messMenuFetchedAtIso ?? this.messMenuFetchedAtIso,
        cachedCampusContactsJson: clearCachedCampusContacts
            ? null
            : (cachedCampusContactsJson ?? this.cachedCampusContactsJson),
        campusContactsFetchedAtIso:
            campusContactsFetchedAtIso ?? this.campusContactsFetchedAtIso,
        stayMode: _normalizeStayMode(stayMode ?? this.stayMode),
        examRemindersEnabled: examRemindersEnabled ?? this.examRemindersEnabled,
        marksAlertsEnabled: marksAlertsEnabled ?? this.marksAlertsEnabled,
        attendanceWarningsEnabled:
            attendanceWarningsEnabled ?? this.attendanceWarningsEnabled,
        noticesFeeAlertsEnabled:
            noticesFeeAlertsEnabled ?? this.noticesFeeAlertsEnabled,
        alertedLowAttendanceSubjects:
            alertedLowAttendanceSubjects ?? this.alertedLowAttendanceSubjects,
        alertedNoticeIds: alertedNoticeIds ?? this.alertedNoticeIds,
        lastAlertedBalanceDue:
            lastAlertedBalanceDue ?? this.lastAlertedBalanceDue,
        hasEstablishedAlertBaseline:
            hasEstablishedAlertBaseline ?? this.hasEstablishedAlertBaseline,
      );

  static String _normalizeStayMode(String raw) => switch (raw.trim().toLowerCase()) {
        'boys' => 'boys',
        'girls' => 'girls',
        'dayscholar' || 'day_scholar' || 'day scholar' => 'dayScholar',
        _ => '',
      };

  Map<String, dynamic> toJson() => {
        'targetAttendance': targetAttendance,
        'themeChoice': themeChoice.name,
        'hideCgpa': hideCgpa,
        'biometricLockEnabled': biometricLockEnabled,
        'classReminderMinutes': classReminderMinutes,
        'classRemindersEnabled': classRemindersEnabled,
        'backgroundSyncHours': backgroundSyncHours,
        'hiddenSubjectCodes': hiddenSubjectCodes.toList(),
        'attendanceSort': attendanceSort,
        'remoteBundleUrl': remoteBundleUrl,
        'portalId': portalId,
        'autoSolveCaptcha': autoSolveCaptcha,
        'use24HourTime': use24HourTime,
        'classNotes': classNotes,
        'subjectGoals': subjectGoals,
        'messMaxBrightness': messMaxBrightness,
        'lastSyncChangesJson': lastSyncChangesJson,
        'lastSyncChangesAtIso': lastSyncChangesAtIso,
        'cachedMessMenuJson': cachedMessMenuJson,
        'messMenuFetchedAtIso': messMenuFetchedAtIso,
        'cachedCampusContactsJson': cachedCampusContactsJson,
        'campusContactsFetchedAtIso': campusContactsFetchedAtIso,
        'stayMode': _normalizeStayMode(stayMode),
        'examRemindersEnabled': examRemindersEnabled,
        'marksAlertsEnabled': marksAlertsEnabled,
        'attendanceWarningsEnabled': attendanceWarningsEnabled,
        'noticesFeeAlertsEnabled': noticesFeeAlertsEnabled,
        'alertedLowAttendanceSubjects': alertedLowAttendanceSubjects.toList(),
        'alertedNoticeIds': alertedNoticeIds.toList(),
        'lastAlertedBalanceDue': lastAlertedBalanceDue,
        'hasEstablishedAlertBaseline': hasEstablishedAlertBaseline,
      };

  factory AppPreferences.fromJson(Map<String, dynamic> j) => AppPreferences(
        targetAttendance: (j['targetAttendance'] as num?)?.toDouble() ?? 75.0,
        themeChoice: AppThemeChoice.values.firstWhere(
          (e) => e.name == j['themeChoice'],
          orElse: () => AppThemeChoice.system,
        ),
        hideCgpa: j['hideCgpa'] as bool? ?? false,
        biometricLockEnabled: j['biometricLockEnabled'] as bool? ?? false,
        classReminderMinutes: (j['classReminderMinutes'] as num?)?.toInt() ?? 10,
        classRemindersEnabled: j['classRemindersEnabled'] as bool? ?? true,
        backgroundSyncHours: (j['backgroundSyncHours'] as num?)?.toInt() ?? 6,
        hiddenSubjectCodes: (j['hiddenSubjectCodes'] as List<dynamic>? ?? [])
            .map((e) => e.toString())
            .toSet(),
        attendanceSort: j['attendanceSort'] as String? ?? 'lowest',
        remoteBundleUrl: j['remoteBundleUrl'] as String? ?? '',
        portalId: j['portalId'] as String? ?? 'cuims_mohali',
        autoSolveCaptcha: j['autoSolveCaptcha'] as bool? ?? true,
        use24HourTime: j['use24HourTime'] as bool? ?? false,
        classNotes: (j['classNotes'] as Map<dynamic, dynamic>? ?? const {}).map(
          (k, v) => MapEntry(k.toString(), v.toString()),
        ),
        subjectGoals:
            (j['subjectGoals'] as Map<dynamic, dynamic>? ?? const {}).map(
          (k, v) => MapEntry(
            k.toString().trim().toUpperCase(),
            (v as num).round().clamp(60, 95),
          ),
        ),
        messMaxBrightness: j['messMaxBrightness'] as bool? ?? true,
        lastSyncChangesJson: (j['lastSyncChangesJson'] as List<dynamic>? ?? const [])
            .whereType<Map<dynamic, dynamic>>()
            .map((m) => m.map((k, v) => MapEntry(k.toString(), v)))
            .toList(),
        lastSyncChangesAtIso: j['lastSyncChangesAtIso'] as String? ?? '',
        cachedMessMenuJson: j['cachedMessMenuJson'] is Map
            ? Map<String, dynamic>.from(
                (j['cachedMessMenuJson'] as Map).map(
                  (k, v) => MapEntry(k.toString(), v),
                ),
              )
            : null,
        messMenuFetchedAtIso: j['messMenuFetchedAtIso'] as String? ?? '',
        cachedCampusContactsJson: j['cachedCampusContactsJson'] is Map
            ? Map<String, dynamic>.from(
                (j['cachedCampusContactsJson'] as Map).map(
                  (k, v) => MapEntry(k.toString(), v),
                ),
              )
            : null,
        campusContactsFetchedAtIso:
            j['campusContactsFetchedAtIso'] as String? ?? '',
        stayMode: _normalizeStayMode(j['stayMode'] as String? ?? ''),
        examRemindersEnabled: j['examRemindersEnabled'] as bool? ?? true,
        marksAlertsEnabled: j['marksAlertsEnabled'] as bool? ?? true,
        attendanceWarningsEnabled:
            j['attendanceWarningsEnabled'] as bool? ?? true,
        noticesFeeAlertsEnabled: j['noticesFeeAlertsEnabled'] as bool? ?? true,
        alertedLowAttendanceSubjects:
            (j['alertedLowAttendanceSubjects'] as List<dynamic>? ?? const [])
                .map((e) => e.toString().trim().toUpperCase())
                .where((s) => s.isNotEmpty)
                .toSet(),
        alertedNoticeIds:
            (j['alertedNoticeIds'] as List<dynamic>? ?? const [])
                .map((e) => e.toString().trim())
                .where((s) => s.isNotEmpty)
                .toSet(),
        lastAlertedBalanceDue:
            (j['lastAlertedBalanceDue'] as num?)?.toDouble() ?? 0.0,
        hasEstablishedAlertBaseline:
            j['hasEstablishedAlertBaseline'] as bool? ?? false,
      );
}
