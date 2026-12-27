import '../../core/portal_adapter.dart';
import '../../core/portal_bundle.dart';
import '../../core/portal_capabilities.dart';
import '../../core/portal_result.dart';
import '../../models/academic_models.dart';
import '../../net/portal_transport.dart';
import '../../webforms/webforms_helper.dart';
import 'cuims_parsers.dart';

/// Live adapter for Chandigarh University Mohali (`https://students.cuchd.in`).
/// Strictly HTTPS-only, FIFO-serialized, rate-paced, and selector-driven via [PortalBundle].
class CuimsMohaliAdapter implements PortalAdapter {
  static const String pinnedHost = 'students.cuchd.in';
  static const Set<String> pinnedHosts = {pinnedHost};

  CuimsMohaliAdapter({
    PortalBundle? bundle,
    PortalTransport? transport,
    this.debugCapture,
  })  : bundle = bundle ?? PortalBundle.cuimsDefault(),
        _transport = transport ??
            PortalTransport(
              bundle: bundle ?? PortalBundle.cuimsDefault(),
              allowedHosts: pinnedHosts,
            ) {
    _parsers = CuimsParsers(this.bundle);
  }

  @override
  final PortalBundle bundle;
  final PortalTransport _transport;
  final CuimsDebugCaptureSink? debugCapture;
  late final CuimsParsers _parsers;
  String _lastUid = '';

  @override
  String get portalId => 'cuims_mohali';

  @override
  String get displayName => 'CUIMS (Mohali)';

  @override
  String get baseUrl => bundle.baseUrl;

  @override
  PortalCapabilities get capabilities => const PortalCapabilities();

  String exportCookiesJson() => _transport.cookieJar.toJsonString();

  void hydrateCookiesJson(String? raw) {
    if (raw != null && raw.isNotEmpty) {
      _transport.cookieJar.loadFromJsonString(raw);
    }
  }

  @override
  Future<PortalResult<void>> login(
    PortalCredentials credentials, {
    CaptchaSolver? captchaSolver,
  }) async {
    try {
      _lastUid = credentials.uid.trim();
      final loginPath = bundle.endpoint('login', '/Login.aspx');

      // Step 1: GET login page & extract initial __VIEWSTATE
      final initialRes = await _transport.get(loginPath, usePacing: false);
      if (initialRes.isErr) {
        await debugCapture?.updateMeta('step1_login.html', {
          'warning': initialRes.failureOrNull?.message,
        });
        return PortalErr(initialRes.failureOrNull!);
      }
      final step1Data = initialRes.dataOrNull!;
      await debugCapture?.saveHtml(
        'step1_login.html',
        statusCode: step1Data.statusCode,
        finalUri: step1Data.finalUri,
        html: step1Data.body,
      );
      final doc1 = WebFormsHelper.parseHtml(step1Data.body);
      if (!WebFormsHelper.hasViewState(doc1)) {
        await debugCapture?.updateMeta('step1_login.html', {
          'warning': 'Missing ASP.NET __VIEWSTATE',
        });
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.parseError,
            message: 'Login page did not return ASP.NET ViewState.',
          ),
        );
      }

      // Step 2: Submit UID (two-step CUIMS login flow)
      final uidField = bundle.selector('loginUserId', 'txtUserId');
      final nextBtn = bundle.selector('loginNextButton', 'btnNext');
      final step1Payload = WebFormsHelper.extractHiddenFields(doc1)
        ..[uidField] = _lastUid
        ..[nextBtn] = 'NEXT';

      final step2Res = await _transport.postForm(
        step1Data.finalUri.toString(),
        step1Payload,
        headers: {
          'Referer': step1Data.finalUri.toString(),
          'Origin': bundle.baseUrl,
        },
      );
      if (step2Res.isErr) {
        await debugCapture?.updateMeta('step2_password.html', {
          'warning': step2Res.failureOrNull?.message,
        });
        return PortalErr(step2Res.failureOrNull!);
      }
      var step2Uri = step2Res.dataOrNull!.finalUri;
      final step2Body = step2Res.dataOrNull!.body;
      final step2Lower = step2Body.toLowerCase();
      var doc2 = WebFormsHelper.parseHtml(step2Body);
      await debugCapture?.saveHtml(
        'step2_password.html',
        statusCode: step2Res.dataOrNull!.statusCode,
        finalUri: step2Uri,
        html: step2Body,
      );

      // Step 3: Explicit Step 2 invalid-UID detection before requesting CAPTCHA
      final captchaImgSel = bundle.selector('captchaImage', '#imgCaptcha');
      final passField = bundle.selector('loginPassword', 'txtLoginPassword');
      final captchaField = bundle.selector('loginCaptchaInput', 'txtcaptcha');
      final loginBtn = bundle.selector('loginSubmitButton', 'btnLogin');

      final hasPasswordInput = doc2.querySelector('input[name="$passField"]') != null ||
          doc2.querySelector('#$passField') != null;
      final hasCaptchaImg = doc2.querySelector(captchaImgSel) != null;
      final uidRejected = step2Lower.contains('invalid user') ||
          step2Lower.contains('invalid uid') ||
          step2Lower.contains('user not found') ||
          step2Lower.contains('does not exist') ||
          step2Lower.contains('not registered') ||
          step2Lower.contains('incorrect user') ||
          step2Lower.contains('invalid login');
      if (uidRejected || (!hasPasswordInput && !hasCaptchaImg)) {
        await debugCapture?.updateMeta('step2_password.html', {
          'warning': 'UID rejected or missing password/CAPTCHA controls',
        });
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.invalidCredentials,
            message: 'CUIMS UID not recognized. Check your UID and try again.',
          ),
        );
      }

      for (var attempt = 1; attempt <= 3; attempt++) {
        final imgEl = doc2.querySelector(captchaImgSel);
        final imgSrc = imgEl?.attributes['src']?.trim();
        String captchaValue = '';
        String? captchaFile;
        var reloadCount = 0;

        if (imgSrc != null && imgSrc.isNotEmpty) {
          if (captchaSolver == null) {
            return const PortalErr(
              PortalFailure(
                code: PortalErrorCode.captchaRequired,
                message: 'CAPTCHA required.',
              ),
            );
          }
          final imgUrl = step2Uri.resolve(imgSrc).toString();
          final bytesRes = await _transport.getBytes(
            imgUrl,
            headers: {'Referer': step2Uri.toString()},
          );
          if (bytesRes.isErr) return PortalErr(bytesRes.failureOrNull!);
          captchaFile = 'captcha_$attempt.png';
          await debugCapture?.saveCaptcha(
            captchaFile,
            bytesRes.dataOrNull!,
            finalUri: Uri.parse(imgUrl),
          );
          final solved = await captchaSolver.solve(
            CaptchaChallenge(
              imageBytes: bytesRes.dataOrNull!,
              attempt: attempt,
              previousRejected: attempt > 1,
              onReload: () async {
                final refreshed = await _transport.getBytes(
                  imgUrl,
                  headers: {'Referer': step2Uri.toString()},
                );
                if (refreshed.isOk) {
                  reloadCount++;
                  final reloadName = 'captcha_${attempt}_reload_$reloadCount.png';
                  captchaFile = reloadName;
                  await debugCapture?.saveCaptcha(
                    reloadName,
                    refreshed.dataOrNull!,
                    finalUri: Uri.parse(imgUrl),
                  );
                }
                return refreshed.dataOrNull;
              },
            ),
          );
          if (solved == null || solved.trim().isEmpty) {
            if (captchaFile != null) {
              await debugCapture?.updateMeta(captchaFile!, {
                'captchaSucceeded': false,
                'warning': 'Cancelled by user',
              });
            }
            return const PortalErr(
              PortalFailure(
                code: PortalErrorCode.cancelled,
                message: 'Cancelled.',
              ),
            );
          }
          captchaValue = solved.trim();
        }

        final payload = WebFormsHelper.extractHiddenFields(doc2)
          ..[passField] = credentials.password
          ..[captchaField] = captchaValue
          ..[loginBtn] = 'LOGIN';

        final loginRes = await _transport.postForm(
          step2Uri.toString(),
          payload,
          headers: {
            'Referer': step2Uri.toString(),
            'Origin': bundle.baseUrl,
          },
        );
        if (loginRes.isErr) {
          if (captchaFile != null) {
            await debugCapture?.updateMeta(captchaFile!, {
              'captchaSucceeded': false,
              'warning': loginRes.failureOrNull?.message,
            });
          }
          return PortalErr(loginRes.failureOrNull!);
        }
        final resData = loginRes.dataOrNull!;
        final body = resData.body;
        final lower = body.toLowerCase();

        await debugCapture?.saveHtml(
          'step3_home.html',
          statusCode: resData.statusCode,
          finalUri: resData.finalUri,
          html: body,
        );

        if (!WebFormsHelper.isLoginPage(body, finalUri: resData.finalUri)) {
          if (captchaFile != null) {
            await debugCapture?.updateMeta(captchaFile!, {
              'captchaSucceeded': true,
            });
          }
          return const PortalOk(null);
        }

        if (lower.contains('invalid captcha') || lower.contains('wrong captcha')) {
          if (captchaFile != null) {
            await debugCapture?.updateMeta(captchaFile!, {
              'captchaSucceeded': false,
              'warning': 'Invalid CAPTCHA',
            });
          }
          step2Uri = resData.finalUri;
          doc2 = WebFormsHelper.parseHtml(body);
          if (attempt == 3) {
            return const PortalErr(
              PortalFailure(
                code: PortalErrorCode.captchaRejected,
                message: 'Invalid CAPTCHA (3 attempts).',
              ),
            );
          }
          continue;
        }

        if (lower.contains('invalid user') ||
            lower.contains('wrong password') ||
            lower.contains('incorrect')) {
          if (captchaFile != null) {
            await debugCapture?.updateMeta(captchaFile!, {
              'warning': 'Credentials rejected after CAPTCHA submit',
            });
          }
          return const PortalErr(
            PortalFailure(
              code: PortalErrorCode.invalidCredentials,
              message: 'Invalid CUIMS UID or password.',
            ),
          );
        }

        if (captchaFile != null) {
          await debugCapture?.updateMeta(captchaFile!, {
            'captchaSucceeded': false,
            'warning': 'Session refused (still on login page)',
          });
        }
        return const PortalErr(
          PortalFailure(
            code: PortalErrorCode.sessionRefused,
            message: 'CUIMS rejected the sign-in attempt. Check credentials or try later.',
          ),
        );
      }

      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.captchaRejected,
          message: 'Unable to verify CAPTCHA.',
        ),
      );
    } finally {
      await debugCapture?.flushSummary();
    }
  }

  @override
  Future<bool> hasValidSession() async {
    final res = await _transport.get(
      bundle.endpoint('studentHome', '/StudentHome.aspx'),
      usePacing: false,
    );
    if (res.isErr) return false;
    final data = res.dataOrNull!;
    return !WebFormsHelper.isLoginPage(data.body, finalUri: data.finalUri);
  }

  @override
  Future<void> logout() => _transport.clearCookies();

  Future<PortalResult<String>> _fetchAuthenticatedHtml(
    String endpointKey,
    String fallback, {
    String? captureFile,
  }) async {
    final res = await _transport.get(bundle.endpoint(endpointKey, fallback));
    if (res.isErr) {
      if (captureFile != null) {
        await debugCapture?.updateMeta(captureFile, {
          'warning': res.failureOrNull?.message,
        });
      }
      return PortalErr(res.failureOrNull!);
    }
    final data = res.dataOrNull!;
    final expired = WebFormsHelper.isLoginPage(data.body, finalUri: data.finalUri);
    if (captureFile != null) {
      await debugCapture?.saveHtml(
        captureFile,
        statusCode: data.statusCode,
        finalUri: data.finalUri,
        html: data.body,
        warning: expired ? 'Redirected to login page (session expired)' : null,
      );
    }
    if (expired) {
      return const PortalErr(
        PortalFailure(
          code: PortalErrorCode.sessionExpired,
          message: 'Your CUIMS session expired. Please sign in again.',
        ),
      );
    }
    return PortalOk(data.body);
  }

  Future<PortalResult<T>> _parseWithCapture<T>(
    String captureFile,
    T Function() parseFn,
    int Function(T value) countFn,
  ) async {
    try {
      final parsed = parseFn();
      await debugCapture?.updateMeta(captureFile, {
        'parsedCount': countFn(parsed),
      });
      return PortalOk(parsed);
    } catch (e) {
      await debugCapture?.updateMeta(captureFile, {
        'parsedCount': 0,
        'warning': 'Parser exception: $e',
      });
      return PortalErr(
        PortalFailure(
          code: PortalErrorCode.parseError,
          message: 'Parser error on $captureFile: $e',
        ),
      );
    }
  }

  @override
  Future<PortalResult<StudentProfile>> fetchProfile() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'profile',
      '/frmStudentProfile.aspx',
      captureFile: 'profile.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'profile.html',
      () => _parsers.parseProfile(htmlRes.dataOrNull!, fallbackUid: _lastUid),
      (p) => p.name.isNotEmpty ? 1 : 0,
    );
  }

  @override
  Future<PortalResult<List<SubjectAttendance>>> fetchAttendance() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'attendance',
      '/frmStudentCourseWiseAttendanceSummary.aspx',
      captureFile: 'attendance.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'attendance.html',
      () => _parsers.parseAttendance(htmlRes.dataOrNull!),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<List<LectureEntry>>> fetchFullAttendanceReport() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'comprehensiveReport',
      '/comprehensive_stud_report.aspx',
      captureFile: 'attendance_full.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    await debugCapture?.updateMeta('attendance_full.html', {'parsedCount': 0});
    // Comprehensive report format varies across sessions; safe empty list if absent.
    return const PortalOk([]);
  }

  @override
  Future<PortalResult<List<TimetableSlot>>> fetchTimetable() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'timetable',
      '/frmMyTimeTable.aspx',
      captureFile: 'timetable.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'timetable.html',
      () => _parsers.parseTimetable(htmlRes.dataOrNull!),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<List<SubjectMarks>>> fetchMarks() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'marks',
      '/frmStudentMarksView.aspx',
      captureFile: 'marks.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'marks.html',
      () => _parsers.parseMarks(htmlRes.dataOrNull!),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<List<SemesterResult>>> fetchResults() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'results',
      '/result.aspx',
      captureFile: 'results.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'results.html',
      () => _parsers.parseResults(htmlRes.dataOrNull!),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<List<ExamScheduleEntry>>> fetchDateSheet({
    String category = 'Regular',
  }) async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'dateSheet',
      '/frmStudentDatesheet.aspx',
      captureFile: 'datesheet.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'datesheet.html',
      () => _parsers.parseDateSheet(htmlRes.dataOrNull!, category: category),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<List<CourseInfo>>> fetchCourses() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'courses',
      '/frmMyCourse.aspx',
      captureFile: 'courses.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'courses.html',
      () => _parsers.parseCourses(htmlRes.dataOrNull!),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<FeeSummary>> fetchFeeStatements() async {
    final detailsRes = await _fetchAuthenticatedHtml(
      'feeDetails',
      '/frmAccountStudentDetails.aspx',
      captureFile: 'fees.html',
    );
    if (detailsRes.isErr) return PortalErr(detailsRes.failureOrNull!);
    final receiptsRes = await _fetchAuthenticatedHtml(
      'feeReceipts',
      '/frmAccountsStudentReceiptList.aspx',
      captureFile: 'fees_receipts.html',
    );
    if (receiptsRes.isErr) return PortalErr(receiptsRes.failureOrNull!);
    return _parseWithCapture(
      'fees.html',
      () => _parsers.parseFeeStatements(detailsRes.dataOrNull!, receiptsRes.dataOrNull!),
      (f) => f.receipts.length,
    );
  }

  @override
  Future<PortalResult<List<LeaveRecord>>> fetchLeaves() async {
    final results = <LeaveRecord>[];
    final targets = [
      ('dutyLeave', '/frmStudentApplyDutyLeave.aspx', 'Duty Leave', 'leaves_duty.html'),
      ('medicalLeave', '/frmStudentMedicalLeaveApply.aspx', 'Medical Leave', 'leaves_medical.html'),
      ('generalLeave', '/frmStudentGeneralLeaveApply.aspx', 'General Leave', 'leaves_general.html'),
    ];
    for (final (key, path, label, file) in targets) {
      final res = await _fetchAuthenticatedHtml(key, path, captureFile: file);
      if (res.isOk) {
        try {
          final parsed = _parsers.parseLeaves(res.dataOrNull!, leaveType: label);
          results.addAll(parsed);
          await debugCapture?.updateMeta(file, {'parsedCount': parsed.length});
        } catch (e) {
          await debugCapture?.updateMeta(file, {'warning': 'Parser exception: $e'});
        }
      }
    }
    return PortalOk(results);
  }

  @override
  Future<PortalResult<HostelInfo>> fetchHostelDetails() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'hostel',
      '/frmStudenHostelDetails.aspx',
      captureFile: 'hostel.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'hostel.html',
      () => _parsers.parseHostel(htmlRes.dataOrNull!),
      (h) => h.isAllocated ? 1 : 0,
    );
  }

  @override
  Future<PortalResult<List<NoticeItem>>> fetchNotices() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'studentHome',
      '/StudentHome.aspx',
      captureFile: 'notices.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'notices.html',
      () => _parsers.parseNotices(htmlRes.dataOrNull!),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<List<MoocCoordinator>>> fetchMoocCoordinators() async {
    final htmlRes = await _fetchAuthenticatedHtml(
      'moocCoordinators',
      '/frmDLLMOOCCoordinatorList.aspx',
      captureFile: 'moocs.html',
    );
    if (htmlRes.isErr) return PortalErr(htmlRes.failureOrNull!);
    return _parseWithCapture(
      'moocs.html',
      () => _parsers.parseMoocCoordinators(htmlRes.dataOrNull!),
      (list) => list.length,
    );
  }

  @override
  Future<PortalResult<AcademicSnapshot>> fetchFullSnapshot({
    AcademicSnapshot? previousSnapshot,
    SyncProgressCallback? onProgress,
  }) async {
    const total = 11;
    final warnings = <String>[];

    Future<PortalResult<T>> guardSection<T>(
      String label,
      int step,
      Future<PortalResult<T>> Function() loader,
    ) async {
      onProgress?.call('Syncing $label ($step/$total)...', step - 1, total);
      try {
        return await loader();
      } catch (e) {
        return PortalErr(
          PortalFailure(
            code: PortalErrorCode.parseError,
            message: 'Failed parsing $label: $e',
          ),
        );
      }
    }

    final profileRes = await guardSection('profile', 1, fetchProfile);
    if (profileRes.isErr &&
        profileRes.failureOrNull!.code == PortalErrorCode.sessionExpired) {
      return PortalErr(profileRes.failureOrNull!);
    }
    final profile = profileRes.dataOrNull ?? previousSnapshot?.profile;
    if (profile == null) {
      return PortalErr(profileRes.failureOrNull!);
    }
    if (profileRes.isErr) {
      warnings.add('Profile kept cached (${profileRes.failureOrNull!.message})');
    }

    T keepOr<T>(
      String label,
      PortalResult<T> res,
      T? previous,
      T fallback,
    ) {
      if (res.isOk) return res.dataOrNull as T;
      final msg = res.failureOrNull?.message ?? 'sync failed';
      warnings.add(previous != null ? '$label kept cached ($msg)' : '$label unavailable ($msg)');
      return previous ?? fallback;
    }

    final attendanceRes = await guardSection('attendance', 2, fetchAttendance);
    if (attendanceRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(attendanceRes.failureOrNull!);
    }
    final attendance = keepOr(
      'Attendance',
      attendanceRes,
      previousSnapshot?.attendance,
      const <SubjectAttendance>[],
    );

    final timetableRes = await guardSection('timetable', 3, fetchTimetable);
    if (timetableRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(timetableRes.failureOrNull!);
    }
    final timetable = keepOr(
      'Timetable',
      timetableRes,
      previousSnapshot?.timetable,
      const <TimetableSlot>[],
    );

    final marksRes = await guardSection('marks', 4, fetchMarks);
    if (marksRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(marksRes.failureOrNull!);
    }
    final marks = keepOr(
      'Marks',
      marksRes,
      previousSnapshot?.marks,
      const <SubjectMarks>[],
    );

    final resultsRes = await guardSection('results', 5, fetchResults);
    if (resultsRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(resultsRes.failureOrNull!);
    }
    final results = keepOr(
      'Results',
      resultsRes,
      previousSnapshot?.results,
      const <SemesterResult>[],
    );

    final dateSheetRes = await guardSection('date sheet', 6, fetchDateSheet);
    if (dateSheetRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(dateSheetRes.failureOrNull!);
    }
    final dateSheet = keepOr(
      'Date sheet',
      dateSheetRes,
      previousSnapshot?.dateSheet,
      const <ExamScheduleEntry>[],
    );

    final coursesRes = await guardSection('courses', 7, fetchCourses);
    if (coursesRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(coursesRes.failureOrNull!);
    }
    final courses = keepOr(
      'Courses',
      coursesRes,
      previousSnapshot?.courses,
      const <CourseInfo>[],
    );

    final feesRes = await guardSection('fees', 8, fetchFeeStatements);
    if (feesRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(feesRes.failureOrNull!);
    }
    final fees = feesRes.isOk
        ? feesRes.dataOrNull
        : () {
            warnings.add(
              previousSnapshot?.feeSummary != null
                  ? 'Fees kept cached (${feesRes.failureOrNull?.message ?? "error"})'
                  : 'Fees unavailable (${feesRes.failureOrNull?.message ?? "error"})',
            );
            return previousSnapshot?.feeSummary;
          }();

    final hostelRes = await guardSection('hostel', 9, fetchHostelDetails);
    if (hostelRes.failureOrNull?.code == PortalErrorCode.sessionExpired) {
      return PortalErr(hostelRes.failureOrNull!);
    }
    final hostel = hostelRes.isOk
        ? hostelRes.dataOrNull
        : () {
            warnings.add(
              previousSnapshot?.hostel != null
                  ? 'Hostel kept cached (${hostelRes.failureOrNull?.message ?? "error"})'
                  : 'Hostel unavailable (${hostelRes.failureOrNull?.message ?? "error"})',
            );
            return previousSnapshot?.hostel;
          }();

    final leavesRes = await guardSection('leaves', 10, fetchLeaves);
    final leaves = keepOr(
      'Leaves',
      leavesRes,
      previousSnapshot?.leaves,
      const <LeaveRecord>[],
    );

    final noticesRes = await guardSection('notices & MOOCs', 11, fetchNotices);
    final notices = keepOr(
      'Notices',
      noticesRes,
      previousSnapshot?.notices,
      const <NoticeItem>[],
    );
    final moocsRes = await fetchMoocCoordinators();
    final moocs = keepOr(
      'MOOCs',
      moocsRes,
      previousSnapshot?.moocCoordinators,
      const <MoocCoordinator>[],
    );
    if (debugCapture != null) {
      await fetchFullAttendanceReport();
      await debugCapture!.flushSummary();
    }

    onProgress?.call('Done', total, total);
    return PortalOk(
      AcademicSnapshot(
        portalId: portalId,
        fetchedAt: DateTime.now(),
        profile: profile,
        attendance: attendance,
        lectures: previousSnapshot?.lectures ?? const [],
        timetable: timetable,
        marks: marks,
        results: results,
        dateSheet: dateSheet,
        courses: courses,
        feeSummary: fees,
        leaves: leaves,
        hostel: hostel,
        notices: notices,
        moocCoordinators: moocs,
        syncWarnings: warnings,
      ),
    );
  }
}
