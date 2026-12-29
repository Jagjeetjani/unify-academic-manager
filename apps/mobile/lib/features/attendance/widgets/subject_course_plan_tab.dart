import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:portal_engine/portal_engine.dart';
import 'package:printing/printing.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';
import '../../../core/widgets/unify_motion.dart';

/// Builds a clean, lightweight Lecture Plan PDF from synced syllabus topics
/// (used for Demo Mode preview and printable fallback when CUIMS hasn't exposed
/// a direct PDF binary download URL yet).
Future<Uint8List> _buildLecturePlanPdfBytes({
  required SubjectAttendance subject,
  required CourseInfo course,
}) async {
  final doc = pw.Document();
  final topics = course.syllabusTopics;

  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(32),
      build: (_) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            'UNIFY · LECTURE PLAN',
            style: pw.TextStyle(
              fontSize: 10,
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.blueGrey600,
            ),
          ),
          pw.SizedBox(height: 8),
          pw.Text(
            course.courseName,
            style: pw.TextStyle(fontSize: 20, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            [
              course.courseCode,
              if (course.section.isNotEmpty) course.section,
              if (course.credits > 0) '${course.credits} credits',
              if (course.faculty.isNotEmpty) course.faculty,
            ].join(' · '),
            style: const pw.TextStyle(fontSize: 11, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 16),
          pw.Divider(),
          pw.SizedBox(height: 12),
          pw.Text(
            'Syllabus Units (${topics.length})',
            style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
          ),
          pw.SizedBox(height: 8),
          for (var i = 0; i < topics.length; i++)
            pw.Padding(
              padding: const pw.EdgeInsets.symmetric(vertical: 4),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    '${i + 1}. ',
                    style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                  ),
                  pw.Expanded(child: pw.Text(topics[i])),
                ],
              ),
            ),
          pw.SizedBox(height: 18),
          pw.Divider(),
          pw.SizedBox(height: 8),
          pw.Text(
            'Delivered so far: ${subject.delivered} lectures',
            style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}

class SubjectCoursePlanTab extends StatefulWidget {
  const SubjectCoursePlanTab({
    super.key,
    required this.subject,
    required this.course,
    required this.isDemoMode,
    required this.goalPercent,
    required this.isCustomGoal,
    required this.isMuted,
    required this.onPickGoal,
    required this.onToggleMute,
    this.onFetchPdf,
    this.lastFetchError,
  });

  final SubjectAttendance subject;
  final CourseInfo? course;
  final bool isDemoMode;
  final int goalPercent;
  final bool isCustomGoal;
  final bool isMuted;
  final VoidCallback onPickGoal;
  final ValueChanged<bool> onToggleMute;
  final Future<Uint8List?> Function(String courseCode, String coursePlanUrl)?
      onFetchPdf;
  final String? Function()? lastFetchError;

  @override
  State<SubjectCoursePlanTab> createState() => _SubjectCoursePlanTabState();
}

class _SubjectCoursePlanTabState extends State<SubjectCoursePlanTab> {
  Uint8List? _pdfBytes;
  List<Uint8List> _pages = const [];
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadPlanPreview();
  }

  @override
  void didUpdateWidget(covariant SubjectCoursePlanTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.subject.subjectCode != widget.subject.subjectCode ||
        oldWidget.course?.courseCode != widget.course?.courseCode) {
      _loadPlanPreview();
    }
  }

  Future<void> _rasterizeAndStore(Uint8List bytes) async {
    final rendered = <Uint8List>[];
    final canRaster = kIsWeb || Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
    if (canRaster) {
      try {
        await for (final page in Printing.raster(bytes, dpi: 110)
            .take(6)
            .timeout(const Duration(seconds: 3))) {
          rendered.add(await page.toPng().timeout(const Duration(seconds: 2)));
          if (rendered.length >= 6) break;
        }
      } catch (_) {
        // Platforms without native rasterizer or slow PDFs fall back cleanly.
      }
    }
    if (!mounted) return;
    setState(() {
      _pdfBytes = bytes;
      _pages = rendered;
      _loading = false;
      _error = null;
    });
  }

  Future<void> _loadPlanPreview() async {
    final course = widget.course;
    final hasCuimsLp = course != null &&
        course.coursePlanUrl.startsWith('cuims://lecture-plan');
    final canAttemptLiveFetch =
        !widget.isDemoMode && widget.onFetchPdf != null;
    final hasTopics = course != null && course.syllabusTopics.isNotEmpty;

    if (!hasCuimsLp && !canAttemptLiveFetch && !hasTopics) {
      setState(() {
        _pdfBytes = null;
        _pages = const [];
        _loading = false;
        _error = null;
      });
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      // 1. Live CUIMS Lecture Plan PDF download (cache-first via AppController).
      // Attempts frmMyCourse.aspx lookup even when coursePlanUrl is empty.
      if (canAttemptLiveFetch) {
        final effectiveCode = (course != null && course.courseCode.trim().isNotEmpty)
            ? course.courseCode.trim()
            : widget.subject.subjectCode.trim();
        final effectiveUrl = hasCuimsLp
            ? course.coursePlanUrl
            : 'cuims://lecture-plan?code=${Uri.encodeQueryComponent(effectiveCode)}';
        final fetched = await widget.onFetchPdf!(effectiveCode, effectiveUrl);
        if (fetched != null && isValidPdfBytes(fetched)) {
          await _rasterizeAndStore(fetched);
          return;
        }
        if (!hasTopics) {
          final reason = widget.lastFetchError?.call()?.trim();
          if (!mounted) return;
          setState(() {
            _pdfBytes = null;
            _pages = const [];
            _loading = false;
            _error = (reason != null && reason.isNotEmpty)
                ? reason
                : "Couldn't load lecture plan PDF";
          });
          return;
        }
      }

      // 2. Demo Mode or syllabus topics fallback PDF (zero network calls).
      if (hasTopics) {
        final bytes = await _buildLecturePlanPdfBytes(
          subject: widget.subject,
          course: course,
        );
        await _rasterizeAndStore(bytes);
        return;
      }

      if (!mounted) return;
      setState(() {
        _pdfBytes = null;
        _pages = const [];
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = "Couldn't load lecture plan PDF";
      });
    }
  }

  void _openFullScreen() {
    HapticFeedback.selectionClick();
    final bytes = _pdfBytes;
    final courseName = widget.course?.courseName ?? widget.subject.subjectName;
    if (bytes == null) return;
    Navigator.of(context, rootNavigator: true).push(
      CupertinoPageRoute<void>(
        builder: (_) => FullScreenPdfViewerPage(
          title: courseName,
          heroTag: 'course-plan-pdf-${widget.subject.subjectCode}',
          pdfBytes: bytes,
          preRenderedPages: _pages,
          fallbackTopics: widget.course?.syllabusTopics ?? const [],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final course = widget.course;
    final topics = course?.syllabusTopics ?? const <String>[];
    final hasCuimsPostbackOnly = course != null &&
        course.coursePlanUrl.startsWith('cuims://lecture-plan');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Open Full Screen Viewer Banner Card
        CuGroupedCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          onTap: _pdfBytes != null ? _openFullScreen : null,
          child: Row(
            children: [
              CuAppIconBadge(
                icon: Icons.open_in_full_rounded,
                color: CuPalette.blue(context),
                size: 34,
                iconSize: 18,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Open Full Screen Viewer',
                      style: CuType.rowTitle.copyWith(
                        color: CuPalette.label(context),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      _pdfBytes != null
                          ? 'Zoom, search, and share PDF'
                          : (hasCuimsPostbackOnly
                              ? 'PDF download available on CUIMS portal'
                              : 'No lecture plan PDF available yet'),
                      style: TextStyle(
                        fontSize: 12,
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: _pdfBytes != null
                    ? CuPalette.tertiaryLabel(context)
                    : CuPalette.secondaryFill(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Embedded Lecture Plan PDF Preview Card (with graceful fallback)
        CuGroupedCard(
          padding: const EdgeInsets.all(14),
          child: _buildPreviewContent(context, topics, hasCuimsPostbackOnly),
        ),

        // Subject Settings
        const CuSectionHeader(
          title: 'Subject Settings',
          padding: EdgeInsets.fromLTRB(4, 18, 4, 8),
        ),
        CuInsetGroupedList(
          dividerIndent: 52,
          children: [
            ListTile(
              leading: CuAppIconBadge(
                icon: Icons.track_changes_rounded,
                color: CuPalette.blue(context),
              ),
              title: Text(
                'Attendance Goal',
                style: CuType.rowTitle.copyWith(fontSize: 15),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.isCustomGoal
                        ? '${widget.goalPercent}% (Custom)'
                        : '${widget.goalPercent}% (Global)',
                    style: TextStyle(
                      fontSize: 13,
                      color: CuPalette.secondaryLabel(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: CuPalette.tertiaryLabel(context),
                  ),
                ],
              ),
              onTap: widget.onPickGoal,
            ),
            SwitchListTile(
              secondary: CuAppIconBadge(
                icon: Icons.visibility_off_rounded,
                color: CuPalette.tertiaryLabel(context),
              ),
              title: Text(
                'Mute from Overall %',
                style: CuType.rowTitle.copyWith(fontSize: 15),
              ),
              value: widget.isMuted,
              onChanged: widget.onToggleMute,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPreviewContent(
    BuildContext context,
    List<String> topics,
    bool hasCuimsPostbackOnly,
  ) {
    if (_loading) {
      return const SizedBox(
        height: 180,
        child: Center(child: CircularProgressIndicator()),
      );
    }

    if (_pages.isNotEmpty) {
      return Column(
        children: [
          Hero(
            tag: 'course-plan-pdf-${widget.subject.subjectCode}',
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                constraints: const BoxConstraints(maxHeight: 280),
                color: Colors.white,
                width: double.infinity,
                child: isReducedMotion(context)
                    ? Image.memory(_pages.first, fit: BoxFit.contain)
                    : TweenAnimationBuilder<double>(
                        key: ValueKey('pdf-page-${widget.subject.subjectCode}'),
                        tween: Tween<double>(begin: 0.0, end: 1.0),
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        builder: (_, alpha, child) =>
                            Opacity(opacity: alpha, child: child),
                        child: Image.memory(_pages.first, fit: BoxFit.contain),
                      ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          StatusPill(
            label: 'Page 1 of ${_pages.length}',
            color: CuPalette.secondaryLabel(context),
          ),
        ],
      );
    }

    if (topics.isNotEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'SYLLABUS SUMMARY',
                  style: CuType.kicker.copyWith(
                    color: CuPalette.secondaryLabel(context),
                  ),
                ),
              ),
              StatusPill(
                label: 'Page 1 of 1',
                color: CuPalette.secondaryLabel(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < topics.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${i + 1}.',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: CuPalette.blue(context),
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      topics[i],
                      style: TextStyle(
                        fontSize: 13.5,
                        color: CuPalette.label(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }

    if (_pdfBytes != null && topics.isEmpty) {
      return Column(
        children: [
          Icon(
            Icons.picture_as_pdf_rounded,
            size: 32,
            color: CuPalette.blue(context),
          ),
          const SizedBox(height: 8),
          Text(
            'Lecture plan PDF ready',
            style: CuType.rowTitle.copyWith(
              fontSize: 15,
              color: CuPalette.label(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Tap "Open Full Screen Viewer" above to view or share.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: CuPalette.secondaryLabel(context),
            ),
          ),
        ],
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        children: [
          Icon(
            Icons.picture_as_pdf_outlined,
            size: 32,
            color: CuPalette.secondaryLabel(context),
          ),
          const SizedBox(height: 10),
          Text(
            _error ??
                (hasCuimsPostbackOnly
                    ? "Couldn't load lecture plan PDF"
                    : 'Lecture plan PDF not uploaded yet'),
            textAlign: TextAlign.center,
            style: CuType.rowTitle.copyWith(
              fontSize: 15,
              color: CuPalette.label(context),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hasCuimsPostbackOnly
                ? 'Tap Retry to fetch the latest PDF from CUIMS.'
                : 'Pull to refresh attendance or retry once uploaded.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12.5,
              color: CuPalette.secondaryLabel(context),
            ),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _loadPlanPreview,
            icon: const Icon(Icons.refresh_rounded, size: 17),
            label: const Text('Retry'),
          ),
        ],
      ),
    );
  }
}

/// Dedicated full-screen pinch-to-zoom PDF viewer with page indicator and share.
class FullScreenPdfViewerPage extends StatefulWidget {
  const FullScreenPdfViewerPage({
    super.key,
    required this.title,
    this.heroTag = '',
    required this.pdfBytes,
    required this.preRenderedPages,
    required this.fallbackTopics,
  });

  final String title;
  final String heroTag;
  final Uint8List pdfBytes;
  final List<Uint8List> preRenderedPages;
  final List<String> fallbackTopics;

  @override
  State<FullScreenPdfViewerPage> createState() =>
      _FullScreenPdfViewerPageState();
}

class _FullScreenPdfViewerPageState extends State<FullScreenPdfViewerPage> {
  final PageController _pageCtrl = PageController();
  int _pageIndex = 0;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pages = widget.preRenderedPages;
    final totalPages = pages.isEmpty ? 1 : pages.length;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Share PDF',
            onPressed: () => Printing.sharePdf(
              bytes: widget.pdfBytes,
              filename: '${widget.title.replaceAll(RegExp(r'\W+'), '_')}_Plan.pdf',
            ),
            icon: const Icon(Icons.ios_share_rounded),
          ),
        ],
      ),
      body: Stack(
        children: [
          if (pages.isNotEmpty)
            PageView.builder(
              controller: _pageCtrl,
              itemCount: pages.length,
              onPageChanged: (i) => setState(() => _pageIndex = i),
              itemBuilder: (_, i) {
                final pageImg = Container(
                  margin: const EdgeInsets.all(12),
                  color: Colors.white,
                  child: Image.memory(pages[i], fit: BoxFit.contain),
                );
                return InteractiveViewer(
                  minScale: 1.0,
                  maxScale: 4.0,
                  child: Center(
                    child: (i == 0 && widget.heroTag.isNotEmpty)
                        ? Hero(tag: widget.heroTag, child: pageImg)
                        : pageImg,
                  ),
                );
              },
            )
          else
            InteractiveViewer(
              minScale: 1.0,
              maxScale: 3.0,
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (var i = 0; i < widget.fallbackTopics.length; i++)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        '${i + 1}. ${widget.fallbackTopics[i]}',
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                ],
              ),
            ),
          Positioned(
            bottom: 20 + MediaQuery.paddingOf(context).bottom,
            left: 0,
            right: 0,
            child: Center(
              child: StatusPill(
                label: 'Page ${_pageIndex + 1} of $totalPages',
                color: CuPalette.blue(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
