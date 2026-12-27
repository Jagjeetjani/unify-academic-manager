import 'dart:typed_data';
import '../models/academic_models.dart';
import 'portal_bundle.dart';
import 'portal_capabilities.dart';
import 'portal_result.dart';

class PortalCredentials {
  const PortalCredentials({required this.uid, required this.password});
  final String uid;
  final String password;
}

class CaptchaChallenge {
  const CaptchaChallenge({
    required this.imageBytes,
    this.attempt = 1,
    this.previousRejected = false,
    this.onReload,
  });

  final Uint8List imageBytes;
  final int attempt;
  final bool previousRejected;
  /// Optional in-place CAPTCHA image reload callback (preserves Step 2 state).
  final Future<Uint8List?> Function()? onReload;
}

/// Pluggable CAPTCHA solver (on-device OCR, manual dialog, or hybrid).
abstract interface class CaptchaSolver {
  Future<String?> solve(CaptchaChallenge challenge);
}

/// Optional diagnostic capture sink used strictly in debug builds to save
/// live portal HTML responses, CAPTCHA PNGs, and `summary.json`.
/// Implementations must never persist passwords or session cookies.
abstract interface class CuimsDebugCaptureSink {
  Future<void> saveHtml(
    String fileName, {
    required int statusCode,
    required Uri finalUri,
    required String html,
    int? parsedCount,
    String? warning,
    Map<String, dynamic>? httpTrace,
  });

  Future<void> saveCaptcha(
    String fileName,
    Uint8List bytes, {
    required Uri finalUri,
    bool? succeeded,
    Map<String, dynamic>? httpTrace,
  });

  Future<void> updateMeta(String key, Map<String, dynamic> patch);

  Future<void> flushSummary();
}

/// Progress callback emitted during full portal sync.
typedef SyncProgressCallback = void Function(String stage, int completed, int total);

/// Strategy contract for university portals (CUIMS Mohali today; CULKO / CGC / Generic later).
abstract interface class PortalAdapter {
  String get portalId;
  String get displayName;
  String get baseUrl;
  PortalCapabilities get capabilities;
  PortalBundle get bundle;

  Future<PortalResult<void>> login(
    PortalCredentials credentials, {
    CaptchaSolver? captchaSolver,
  });

  Future<bool> hasValidSession();
  Future<void> logout();

  Future<PortalResult<StudentProfile>> fetchProfile();
  Future<PortalResult<List<SubjectAttendance>>> fetchAttendance();
  Future<PortalResult<List<LectureEntry>>> fetchFullAttendanceReport();
  Future<PortalResult<List<LectureEntry>>> fetchSubjectLectures(
    SubjectAttendance subject,
  );
  Future<PortalResult<List<TimetableSlot>>> fetchTimetable();
  Future<PortalResult<List<SubjectMarks>>> fetchMarks();
  Future<PortalResult<List<SemesterResult>>> fetchResults();
  Future<PortalResult<List<ExamScheduleEntry>>> fetchDateSheet({
    String category = 'Regular',
  });
  Future<PortalResult<List<CourseInfo>>> fetchCourses();
  Future<PortalResult<FeeSummary>> fetchFeeStatements();
  Future<PortalResult<List<LeaveRecord>>> fetchLeaves();
  Future<PortalResult<HostelInfo>> fetchHostelDetails();
  Future<PortalResult<List<NoticeItem>>> fetchNotices();
  Future<PortalResult<List<MoocCoordinator>>> fetchMoocCoordinators();
  Future<PortalResult<MessBarcodeToken>> fetchMessBarcode();

  Future<PortalResult<AcademicSnapshot>> fetchFullSnapshot({
    AcademicSnapshot? previousSnapshot,
    SyncProgressCallback? onProgress,
  });
}

/// Registry enabling pluggable multi-university support without UI changes.
class PortalRegistry {
  final Map<String, PortalAdapter Function(PortalBundle bundle)> _factories = {};

  void register(
    String portalId,
    PortalAdapter Function(PortalBundle bundle) factory,
  ) {
    _factories[portalId] = factory;
  }

  List<String> get registeredPortalIds => _factories.keys.toList(growable: false);

  PortalAdapter create(String portalId, PortalBundle bundle) {
    final factory = _factories[portalId];
    if (factory == null) {
      throw ArgumentError.value(portalId, 'portalId', 'Portal adapter not registered');
    }
    return factory(bundle);
  }
}
