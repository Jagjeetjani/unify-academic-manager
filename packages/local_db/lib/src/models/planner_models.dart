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
    this.portalId = 'cuims_demo',
    this.autoSolveCaptcha = true,
    this.use24HourTime = false,
    this.classNotes = const {},
    this.subjectGoals = const {},
    this.messMaxBrightness = true,
    this.messPassMode = 'both',
    this.lastSyncChangesJson = const [],
    this.lastSyncChangesAtIso = '',
    this.cachedMessMenuJson,
    this.messMenuFetchedAtIso = '',
    this.stayMode = '',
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
  /// Valid values: `'both'`, `'qr'`, `'barcode'`.
  final String messPassMode;
  /// Up to 5 lightweight serialized sync diff items for the Home "What Changed" feed.
  final List<Map<String, dynamic>> lastSyncChangesJson;
  /// ISO-8601 timestamp of the sync that produced [lastSyncChangesJson].
  final String lastSyncChangesAtIso;
  /// Cached remote/bundled weekly mess menu JSON (anonymous, zero PII).
  final Map<String, dynamic>? cachedMessMenuJson;
  /// ISO-8601 timestamp of the last successful remote mess menu fetch.
  final String messMenuFetchedAtIso;
  /// Valid values: `''` (unset / hostel-enabled), `'boys'`, `'girls'`, `'dayScholar'`.
  final String stayMode;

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
    String? messPassMode,
    List<Map<String, dynamic>>? lastSyncChangesJson,
    String? lastSyncChangesAtIso,
    Map<String, dynamic>? cachedMessMenuJson,
    bool clearCachedMessMenu = false,
    String? messMenuFetchedAtIso,
    String? stayMode,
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
        messPassMode: _normalizeMessPassMode(messPassMode ?? this.messPassMode),
        lastSyncChangesJson: lastSyncChangesJson ?? this.lastSyncChangesJson,
        lastSyncChangesAtIso: lastSyncChangesAtIso ?? this.lastSyncChangesAtIso,
        cachedMessMenuJson: clearCachedMessMenu
            ? null
            : (cachedMessMenuJson ?? this.cachedMessMenuJson),
        messMenuFetchedAtIso: messMenuFetchedAtIso ?? this.messMenuFetchedAtIso,
        stayMode: _normalizeStayMode(stayMode ?? this.stayMode),
      );

  static String _normalizeStayMode(String raw) => switch (raw.trim().toLowerCase()) {
        'boys' => 'boys',
        'girls' => 'girls',
        'dayscholar' || 'day_scholar' || 'day scholar' => 'dayScholar',
        _ => '',
      };

  static String _normalizeMessPassMode(String raw) => switch (raw.trim().toLowerCase()) {
        'qr' => 'qr',
        'barcode' => 'barcode',
        _ => 'both',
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
        'messPassMode': _normalizeMessPassMode(messPassMode),
        'lastSyncChangesJson': lastSyncChangesJson,
        'lastSyncChangesAtIso': lastSyncChangesAtIso,
        'cachedMessMenuJson': cachedMessMenuJson,
        'messMenuFetchedAtIso': messMenuFetchedAtIso,
        'stayMode': _normalizeStayMode(stayMode),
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
        portalId: j['portalId'] as String? ?? 'cuims_demo',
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
        messPassMode: _normalizeMessPassMode(
          j['messPassMode'] as String? ?? 'both',
        ),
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
        stayMode: _normalizeStayMode(j['stayMode'] as String? ?? ''),
      );
}
