import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/unify_motion.dart';

/// Calibrated academic marks semantic color bands (distinct from 75% attendance).
/// - `>= 80%`: Apple System Green
/// - `65% – 79.9%`: Apple System Blue
/// - `50% – 64.9%`: Apple System Orange
/// - `< 50%`: Apple System Red
Color marksScoreColor(BuildContext context, double pct) {
  if (pct >= 80.0) return CuPalette.green(context);
  if (pct >= 65.0) return CuPalette.blue(context);
  if (pct >= 50.0) return CuPalette.orange(context);
  return CuPalette.red(context);
}

/// Formats a subject's full name into a clean, human-readable perimeter label
/// without ever emitting course codes, orphan suffixes (`- I`), or mid-word clips.
String formatPetalLabel(String fullName) {
  var s = fullName.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (s.isEmpty) return 'Subject';

  // Always strip trailing Roman/numeric part suffixes so "- I" never wraps onto its own line.
  s = s
      .replaceFirst(RegExp(r'\s*[-–:]\s*(?:I{1,3}|IV|V|VI|\d+)$', caseSensitive: false), '')
      .replaceFirst(RegExp(r'\s*\((?:I{1,3}|IV|V|VI|\d+)\)$', caseSensitive: false), '')
      .trim();

  final lower = s.toLowerCase();
  if (lower.startsWith('universal human values')) return 'Ethics & Values';
  if (lower.contains('critical enquiry') && lower.contains('research')) {
    return 'Research Methods';
  }
  if (lower.contains('probability') && lower.contains('statistic')) {
    return 'Prob. & Stats';
  }
  if (lower.contains('database management system')) return 'DBMS';
  if (lower.contains('object oriented') || lower.contains('object-oriented')) {
    return 'OOP';
  }
  if (lower.contains('organization') && lower.contains('architecture')) {
    return 'Comp. Org.';
  }
  if (lower.contains('data structure') && lower.contains('algorithm')) {
    return 'DSA';
  }
  if (lower.contains('design') && lower.contains('algorithm')) {
    return 'Algorithm Design';
  }
  if (lower.contains('operating system')) return 'OS';
  if (lower.contains('computer network')) return 'Comp. Networks';
  if (lower.contains('software engineering')) return 'Software Engg.';
  if (lower.contains('discrete math')) return 'Discrete Maths';
  if (lower.contains('theory of computation')) return 'Theory of Comp.';
  if (lower.contains('entrepreneurship mindset')) return 'Entrepreneurship';
  if (lower.contains('artificial intelligence')) return 'AI';
  if (lower.contains('machine learning')) return 'Machine Learning';
  if (lower.contains('digital electronics')) return 'Digital Elec.';
  if (lower.contains('full stack') || lower.contains('web development')) {
    return 'Web Dev.';
  }

  s = s.replaceAll(RegExp(r'\s+and\s+', caseSensitive: false), ' & ');

  if (s.length > 16) {
    const replacements = <String, String>{
      'Computer': 'Comp.',
      'Organization': 'Org.',
      'Programming': 'Prog.',
      'Engineering': 'Engg.',
      'Management': 'Mgmt.',
      'Mathematics': 'Maths',
      'Communication': 'Comm.',
      'Development': 'Dev.',
      'Architecture': 'Arch.',
      'Intelligence': 'Intel.',
      'Technology': 'Tech.',
      'Systems': 'Sys.',
      'Applications': 'Apps',
      'Introduction to': 'Intro to',
      'Fundamentals of': 'Fundamentals',
      'Principles of': 'Principles',
    };
    for (final entry in replacements.entries) {
      s = s.replaceAll(
        RegExp('\\b${RegExp.escape(entry.key)}\\b', caseSensitive: false),
        entry.value,
      );
    }
  }
  return s;
}

class _PetalHitTarget {
  const _PetalHitTarget({
    required this.index,
    required this.startAngle,
    required this.sweepAngle,
    required this.labelRect,
  });

  final int index;
  final double startAngle;
  final double sweepAngle;
  final Rect labelRect;
}

class _ChartGeometry {
  const _ChartGeometry({
    required this.center,
    required this.hubRadius,
    required this.outerRadius,
  });

  final Offset center;
  final double hubRadius;
  final double outerRadius;
}

/// Interactive Nightingale Polar Petal Rose Chart painted with crisp Apple HIG
/// geometry, translucent rounded wedges, an accurate `80% Target` dashed ring,
/// radial pop-out selection, leader lines, and edge-clamped 2-line labels.
class PolarPetalChart extends StatefulWidget {
  const PolarPetalChart({
    super.key,
    required this.marks,
    required this.averagePercentage,
    required this.selectedSubjectCode,
    required this.topSubjectCode,
    required this.blurred,
    required this.onSelectPetal,
  });

  final List<SubjectMarks> marks;
  final double averagePercentage;
  final String? selectedSubjectCode;
  final String? topSubjectCode;
  final bool blurred;
  final ValueChanged<String> onSelectPetal;

  @override
  State<PolarPetalChart> createState() => _PolarPetalChartState();
}

class _PolarPetalChartState extends State<PolarPetalChart>
    with TickerProviderStateMixin {
  late final AnimationController _selectAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1.0,
  );
  late final AnimationController _bloomAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  bool _bloomStarted = false;

  String? _prevSelectedCode;
  List<_PetalHitTarget> _lastTargets = const [];
  _ChartGeometry? _lastGeometry;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_bloomStarted) {
      _bloomStarted = true;
      if (isReducedMotion(context)) {
        _bloomAnim.value = 1.0;
      } else {
        _bloomAnim.forward();
      }
    }
  }

  @override
  void didUpdateWidget(covariant PolarPetalChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedSubjectCode != widget.selectedSubjectCode) {
      _prevSelectedCode = oldWidget.selectedSubjectCode;
      if (isReducedMotion(context)) {
        _selectAnim.value = 1.0;
      } else {
        _selectAnim.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _bloomAnim.dispose();
    _selectAnim.dispose();
    super.dispose();
  }

  double _normalizeAngle(double a) {
    var out = a % (math.pi * 2);
    if (out < 0) out += math.pi * 2;
    return out;
  }

  void _handleTapDown(TapDownDetails details) {
    if (widget.marks.length < 3 || _lastGeometry == null) return;
    final pos = details.localPosition;
    final geo = _lastGeometry!;
    final dx = pos.dx - geo.center.dx;
    final dy = pos.dy - geo.center.dy;
    final dist = math.sqrt(dx * dx + dy * dy);

    // Tapping the center hub resets selection to the top subject cleanly.
    if (dist <= geo.hubRadius) {
      final top = widget.topSubjectCode;
      if (top != null && top != widget.selectedSubjectCode) {
        HapticFeedback.selectionClick();
        widget.onSelectPetal(top);
      }
      return;
    }

    // 1. Check perimeter label bounding rects first (generous tap zone).
    for (final target in _lastTargets) {
      if (target.labelRect.inflate(6).contains(pos)) {
        final code = widget.marks[target.index].subjectCode;
        HapticFeedback.selectionClick();
        widget.onSelectPetal(code);
        return;
      }
    }

    // 2. Polar wedge hit-test across [hubRadius, outerRadius + 18].
    if (dist > geo.hubRadius && dist <= geo.outerRadius + 18) {
      final tapAngle = _normalizeAngle(math.atan2(dy, dx));
      for (final target in _lastTargets) {
        final start = _normalizeAngle(target.startAngle);
        final rel = _normalizeAngle(tapAngle - start);
        if (rel >= 0 && rel <= target.sweepAngle) {
          final code = widget.marks[target.index].subjectCode;
          HapticFeedback.selectionClick();
          widget.onSelectPetal(code);
          return;
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.marks.length < 3) {
      return _CompactPolarFallback(
        marks: widget.marks,
        selectedSubjectCode: widget.selectedSubjectCode,
        blurred: widget.blurred,
        onSelectPetal: widget.onSelectPetal,
      );
    }

    final isDark = CuPalette.isDark(context);
    final cardColor = CuPalette.cardBg(context);
    final labelColor = CuPalette.label(context);
    final secondaryColor = CuPalette.secondaryLabel(context);
    final guideColor = isDark
        ? Colors.white.withValues(alpha: 0.16)
        : Colors.black.withValues(alpha: 0.10);
    final ring80Color = isDark
        ? Colors.white.withValues(alpha: 0.42)
        : Colors.black.withValues(alpha: 0.30);
    final leaderColor = isDark
        ? Colors.white.withValues(alpha: 0.24)
        : Colors.black.withValues(alpha: 0.18);
    final petalColors = [
      for (final m in widget.marks)
        widget.blurred
            ? CuPalette.secondaryFill(context)
            : marksScoreColor(context, m.percentage),
    ];

    return LayoutBuilder(
      builder: (_, constraints) {
        final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : 300.0;
        final labelReserve = (width * 0.26).clamp(78.0, 104.0);
        final outerRadius = ((width - labelReserve * 2) / 2).clamp(60.0, 92.0);
        final hubRadius = (outerRadius * 0.35).clamp(26.0, 35.0);
        final chartHeight = (outerRadius + 14 + 44) * 2;
        final center = Offset(width / 2, chartHeight / 2);

        _lastGeometry = _ChartGeometry(
          center: center,
          hubRadius: hubRadius,
          outerRadius: outerRadius,
        );

        return AnimatedBuilder(
          animation: Listenable.merge([_bloomAnim, _selectAnim]),
          builder: (_, __) {
            final bloom = _bloomAnim.value;
            final selT = Curves.easeOutCubic.transform(_selectAnim.value);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: _handleTapDown,
              child: SizedBox(
                width: width,
                height: chartHeight,
                child: CustomPaint(
                  painter: _PolarPetalPainter(
                    marks: widget.marks,
                    petalColors: petalColors,
                    averagePercentage: widget.averagePercentage,
                    selectedSubjectCode: widget.selectedSubjectCode,
                    prevSelectedCode: _prevSelectedCode,
                    selectProgress: selT,
                    bloomProgress: bloom,
                    blurred: widget.blurred,
                    isDark: isDark,
                    cardColor: cardColor,
                    labelColor: labelColor,
                    secondaryColor: secondaryColor,
                    guideColor: guideColor,
                    ring80Color: ring80Color,
                    leaderColor: leaderColor,
                    hubRadius: hubRadius,
                    outerRadius: outerRadius,
                    onTargetsComputed: (targets) => _lastTargets = targets,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _PolarPetalPainter extends CustomPainter {
  _PolarPetalPainter({
    required this.marks,
    required this.petalColors,
    required this.averagePercentage,
    required this.selectedSubjectCode,
    required this.prevSelectedCode,
    required this.selectProgress,
    required this.bloomProgress,
    required this.blurred,
    required this.isDark,
    required this.cardColor,
    required this.labelColor,
    required this.secondaryColor,
    required this.guideColor,
    required this.ring80Color,
    required this.leaderColor,
    required this.hubRadius,
    required this.outerRadius,
    required this.onTargetsComputed,
  });

  final List<SubjectMarks> marks;
  final List<Color> petalColors;
  final double averagePercentage;
  final String? selectedSubjectCode;
  final String? prevSelectedCode;
  final double selectProgress;
  final double bloomProgress;
  final bool blurred;
  final bool isDark;
  final Color cardColor;
  final Color labelColor;
  final Color secondaryColor;
  final Color guideColor;
  final Color ring80Color;
  final Color leaderColor;
  final double hubRadius;
  final double outerRadius;
  final ValueChanged<List<_PetalHitTarget>> onTargetsComputed;

  double _selectionWeightFor(String code) {
    final isNow = code == selectedSubjectCode;
    final wasPrev = code == prevSelectedCode;
    if (isNow && wasPrev) return 1.0;
    if (isNow) return selectProgress;
    if (wasPrev) return 1.0 - selectProgress;
    return 0.0;
  }

  Path _buildRoundedPetalPath({
    required Offset center,
    required double rIn,
    required double rOut,
    required double startAngle,
    required double endAngle,
  }) {
    final sweep = endAngle - startAngle;
    final radialLen = rOut - rIn;
    if (radialLen <= 2.0 || sweep <= 0.02) {
      return Path();
    }

    final cornerOut =
        math.min(7.5, math.min(radialLen * 0.35, rOut * sweep * 0.28));
    final cornerIn =
        math.min(3.0, math.min(radialLen * 0.18, rIn * sweep * 0.22));
    final daOut = cornerOut / rOut;
    final daIn = cornerIn / rIn;

    Offset polar(double r, double a) =>
        Offset(center.dx + math.cos(a) * r, center.dy + math.sin(a) * r);

    final path = Path()..moveTo(polar(rIn, startAngle + daIn).dx, polar(rIn, startAngle + daIn).dy);

    // Inner arc (clockwise from start -> end)
    path.arcTo(
      Rect.fromCircle(center: center, radius: rIn),
      startAngle + daIn,
      sweep - daIn * 2,
      false,
    );

    // Bottom-right / inner-end corner
    final pInEndCorner = polar(rIn, endAngle);
    final pInEndSide = polar(rIn + cornerIn, endAngle);
    path.quadraticBezierTo(
      pInEndCorner.dx,
      pInEndCorner.dy,
      pInEndSide.dx,
      pInEndSide.dy,
    );

    // Outer-end radial side
    final pOutEndSide = polar(rOut - cornerOut, endAngle);
    path.lineTo(pOutEndSide.dx, pOutEndSide.dy);

    // Outer-end rounded corner
    final pOutEndCorner = polar(rOut, endAngle);
    final pOutEndArc = polar(rOut, endAngle - daOut);
    path.quadraticBezierTo(
      pOutEndCorner.dx,
      pOutEndCorner.dy,
      pOutEndArc.dx,
      pOutEndArc.dy,
    );

    // Outer arc (counter-clockwise back to start)
    path.arcTo(
      Rect.fromCircle(center: center, radius: rOut),
      endAngle - daOut,
      -(sweep - daOut * 2),
      false,
    );

    // Outer-start rounded corner
    final pOutStartCorner = polar(rOut, startAngle);
    final pOutStartSide = polar(rOut - cornerOut, startAngle);
    path.quadraticBezierTo(
      pOutStartCorner.dx,
      pOutStartCorner.dy,
      pOutStartSide.dx,
      pOutStartSide.dy,
    );

    // Inner-start radial side + corner
    final pInStartSide = polar(rIn + cornerIn, startAngle);
    path.lineTo(pInStartSide.dx, pInStartSide.dy);

    final pInStartCorner = polar(rIn, startAngle);
    final pInStartArc = polar(rIn, startAngle + daIn);
    path.quadraticBezierTo(
      pInStartCorner.dx,
      pInStartCorner.dy,
      pInStartArc.dx,
      pInStartArc.dy,
    );

    path.close();
    return path;
  }

  void _drawDashedCircle(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint, {
    double dashLen = 4.5,
    double gapLen = 4.0,
  }) {
    final circ = 2 * math.pi * radius;
    final step = dashLen + gapLen;
    final count = (circ / step).floor().clamp(8, 240);
    final dashAngle = (dashLen / circ) * 2 * math.pi;
    final rect = Rect.fromCircle(center: center, radius: radius);
    for (var i = 0; i < count; i++) {
      final a = -math.pi / 2 + (i / count) * 2 * math.pi;
      canvas.drawArc(rect, a, dashAngle, false, paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final n = marks.length;
    final sectorSweep = (math.pi * 2) / n;
    final gapDeg = (4.5 - (n - 4) * 0.14).clamp(3.2, 4.5);
    final gapRad = gapDeg * math.pi / 180.0;
    final petalSpan = outerRadius - hubRadius;
    final r80 = hubRadius + petalSpan * 0.80;
    final rIn = hubRadius + 2.5;

    // 1. Subtle 100% outer guide ring & inner dashed 80% ring
    canvas.drawCircle(
      center,
      outerRadius,
      Paint()
        ..color = guideColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

    final dashPaintBase = Paint()
      ..color = ring80Color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;
    _drawDashedCircle(canvas, center, r80, dashPaintBase);

    // 2. Draw unselected petals first, then active petal on top so pop/glow layers cleanly.
    final drawOrder = List<int>.generate(n, (i) => i)
      ..sort((a, b) => _selectionWeightFor(marks[a].subjectCode)
          .compareTo(_selectionWeightFor(marks[b].subjectCode)));

    final targets = <_PetalHitTarget>[];
    final labelDrafts = <_LabelDraft>[];

    for (var i = 0; i < n; i++) {
      final sectorStart = -math.pi / 2 + i * sectorSweep;
      final midAngle = sectorStart + sectorSweep / 2;
      final m = marks[i];
      final selWeight = _selectionWeightFor(m.subjectCode);
      final pct = blurred ? 58.0 : m.percentage.clamp(8.0, 100.0);
      final targetR = hubRadius + petalSpan * (pct / 100.0);

      // Compute perimeter label layout first so we can separate vertical collisions.
      final leaderStart = Offset(
        center.dx + math.cos(midAngle) * (outerRadius + 1.5),
        center.dy + math.sin(midAngle) * (outerRadius + 1.5),
      );
      final leaderLen = selWeight > 0.2 ? 12.0 : 9.5;
      final leaderEnd = Offset(
        center.dx + math.cos(midAngle) * (outerRadius + leaderLen),
        center.dy + math.sin(midAngle) * (outerRadius + leaderLen),
      );

      final cosA = math.cos(midAngle);
      final textAlign = cosA > 0.28
          ? TextAlign.left
          : (cosA < -0.28 ? TextAlign.right : TextAlign.center);
      final maxLabelW = (textAlign == TextAlign.center
              ? (size.width * 0.36)
              : (cosA > 0
                  ? (size.width - leaderEnd.dx - 6)
                  : (leaderEnd.dx - 6)))
          .clamp(62.0, 102.0);

      final shortName = formatPetalLabel(m.subjectName);
      final nameTp = TextPainter(
        text: TextSpan(
          text: shortName,
          style: TextStyle(
            fontSize: selWeight > 0.5 ? 10.4 : 9.8,
            fontWeight: selWeight > 0.5 ? FontWeight.w700 : FontWeight.w500,
            color: selWeight > 0.5 ? labelColor : secondaryColor,
            height: 1.15,
          ),
        ),
        textAlign: textAlign,
        maxLines: 2,
        ellipsis: '…',
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxLabelW);

      final pctText =
          blurred ? '••%' : '${m.percentage.toStringAsFixed(1)}%';
      final pctTp = TextPainter(
        text: TextSpan(
          text: pctText,
          style: TextStyle(
            fontSize: 10.8,
            fontWeight: FontWeight.w700,
            color: (!blurred && selWeight > 0.5) ? petalColors[i] : labelColor,
            height: 1.18,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textAlign: textAlign,
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: maxLabelW);

      final blockW = math.max(nameTp.width, pctTp.width);
      final blockH = nameTp.height + 1.0 + pctTp.height;

      double rawLeft;
      if (textAlign == TextAlign.left) {
        rawLeft = leaderEnd.dx + 4;
      } else if (textAlign == TextAlign.right) {
        rawLeft = leaderEnd.dx - 4 - blockW;
      } else {
        rawLeft = leaderEnd.dx - blockW / 2;
      }
      final clampedLeft = rawLeft
          .clamp(4.0, math.max(4.0, size.width - 4.0 - blockW))
          .toDouble();

      double rawTop;
      final sinA = math.sin(midAngle);
      if (sinA < -0.78) {
        rawTop = leaderEnd.dy - blockH - 2;
      } else if (sinA > 0.78) {
        rawTop = leaderEnd.dy + 2;
      } else {
        rawTop = leaderEnd.dy - blockH / 2;
      }
      final clampedTop = rawTop
          .clamp(2.0, math.max(2.0, size.height - 2.0 - blockH))
          .toDouble();

      labelDrafts.add(_LabelDraft(
        index: i,
        midAngle: midAngle,
        cosA: cosA,
        sinA: sinA,
        textAlign: textAlign,
        leaderStart: leaderStart,
        leaderEnd: leaderEnd,
        nameTp: nameTp,
        pctTp: pctTp,
        rect: Rect.fromLTWH(clampedLeft, clampedTop, blockW, blockH),
        targetR: targetR,
        sectorStart: sectorStart,
        sectorSweep: sectorSweep,
      ));
    }

    // Separate vertical collisions independently on left and right semicircles.
    void resolveSide(List<_LabelDraft> side) {
      side.sort((a, b) => a.rect.center.dy.compareTo(b.rect.center.dy));
      const minGap = 3.5;
      for (var k = 1; k < side.length; k++) {
        final prev = side[k - 1].rect;
        final curr = side[k].rect;
        if (curr.top < prev.bottom + minGap &&
            curr.left < prev.right + 4 &&
            curr.right > prev.left - 4) {
          final dy = (prev.bottom + minGap) - curr.top;
          final nextTop = (curr.top + dy)
              .clamp(2.0, math.max(2.0, size.height - 2.0 - curr.height))
              .toDouble();
          side[k].rect = Rect.fromLTWH(curr.left, nextTop, curr.width, curr.height);
        }
      }
      // Pull up softly if last item hit bottom edge.
      for (var k = side.length - 2; k >= 0; k--) {
        final next = side[k + 1].rect;
        final curr = side[k].rect;
        if (curr.bottom + minGap > next.top &&
            curr.left < next.right + 4 &&
            curr.right > next.left - 4) {
          final dy = (curr.bottom + minGap) - next.top;
          final nextTop = (curr.top - dy)
              .clamp(2.0, math.max(2.0, size.height - 2.0 - curr.height))
              .toDouble();
          side[k].rect = Rect.fromLTWH(curr.left, nextTop, curr.width, curr.height);
        }
      }
    }

    resolveSide(labelDrafts.where((d) => d.cosA > 0.2).toList());
    resolveSide(labelDrafts.where((d) => d.cosA < -0.2).toList());

    for (final d in labelDrafts) {
      targets.add(_PetalHitTarget(
        index: d.index,
        startAngle: d.sectorStart,
        sweepAngle: d.sectorSweep,
        labelRect: d.rect,
      ));
    }
    onTargetsComputed(targets);

    // Draw petals in z-order with staggered clockwise radial bloom on first mount.
    for (final idx in drawOrder) {
      final d = labelDrafts[idx];
      final selWeight = _selectionWeightFor(marks[idx].subjectCode);
      final staggerStart = n > 1 ? (idx / n) * 0.32 : 0.0;
      final localT = ((bloomProgress - staggerStart) / (1.0 - staggerStart))
          .clamp(0.0, 1.0);
      final easedPetal = Curves.easeOutCubic.transform(localT);
      final popOut = 6.0 * selWeight;
      final rOut =
          rIn + ((d.targetR - rIn).clamp(4.0, 200.0)) * easedPetal + popOut * easedPetal;
      final a0 = d.sectorStart + gapRad / 2;
      final a1 = d.sectorStart + d.sectorSweep - gapRad / 2;
      final path = _buildRoundedPetalPath(
        center: center,
        rIn: rIn,
        rOut: rOut,
        startAngle: a0,
        endAngle: a1,
      );
      if (path.getBounds().isEmpty) continue;

      final baseColor = petalColors[idx];
      final idleAlpha = isDark ? 0.42 : 0.46;
      final activeAlpha = isDark ? 0.90 : 0.88;
      final fillAlpha = idleAlpha + (activeAlpha - idleAlpha) * selWeight;

      if (selWeight > 0.08 && !blurred) {
        canvas.drawPath(
          path,
          Paint()
            ..color = baseColor.withValues(alpha: 0.28 * selWeight)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.0),
        );
      }

      canvas.drawPath(
        path,
        Paint()
          ..color = baseColor.withValues(alpha: blurred ? 0.45 : fillAlpha)
          ..style = PaintingStyle.fill,
      );

      // Subtle architectural rim stroke on selected petal
      if (selWeight > 0.1) {
        canvas.drawPath(
          path,
          Paint()
            ..color = (blurred ? secondaryColor : baseColor)
                .withValues(alpha: (isDark ? 0.95 : 0.72) * selWeight)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.45,
        );
      }

      // White-ringed circular marker dot inset near active petal tip
      if (selWeight > 0.35 && bloomProgress > 0.7 && !blurred) {
        final dotR = math.max(rIn + 6, rOut - 8.5);
        final dotCenter = Offset(
          center.dx + math.cos(d.midAngle) * dotR,
          center.dy + math.sin(d.midAngle) * dotR,
        );
        canvas.drawCircle(
          dotCenter,
          4.5,
          Paint()
            ..color = Colors.white.withValues(alpha: selWeight)
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          dotCenter,
          2.6,
          Paint()
            ..color = baseColor.withValues(alpha: selWeight)
            ..style = PaintingStyle.fill,
        );
      }
    }

    // 3. Soft translucent overlay of the 80% Target dashed ring so it reads through petals.
    // The "80% Target" label itself lives cleanly in the card legend below so it never overlaps wedges.
    _drawDashedCircle(
      canvas,
      center,
      r80,
      Paint()
        ..color = (isDark ? Colors.white : Colors.black).withValues(alpha: 0.24)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..strokeCap = StrokeCap.round,
    );

    // 4. Leader lines & crisp 2-line perimeter labels
    for (final d in labelDrafts) {
      final selWeight = _selectionWeightFor(marks[d.index].subjectCode);
      final linePaint = Paint()
        ..color = selWeight > 0.5 && !blurred
            ? petalColors[d.index].withValues(alpha: 0.75)
            : leaderColor
        ..strokeWidth = selWeight > 0.5 ? 1.3 : 0.9
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(d.leaderStart, d.leaderEnd, linePaint);

      final nameDx = switch (d.textAlign) {
        TextAlign.left => d.rect.left,
        TextAlign.right => d.rect.right - d.nameTp.width,
        _ => d.rect.center.dx - d.nameTp.width / 2,
      };
      final pctDx = switch (d.textAlign) {
        TextAlign.left => d.rect.left,
        TextAlign.right => d.rect.right - d.pctTp.width,
        _ => d.rect.center.dx - d.pctTp.width / 2,
      };
      d.nameTp.paint(canvas, Offset(nameDx, d.rect.top));
      d.pctTp.paint(canvas, Offset(pctDx, d.rect.top + d.nameTp.height + 1.0));
    }

    // 6. Center hub circle (card surface fill + soft ambient shadow + crisp hairline)
    canvas.drawCircle(
      center.translate(0, 2),
      hubRadius,
      Paint()
        ..color = Colors.black.withValues(alpha: isDark ? 0.42 : 0.10)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7.0),
    );
    canvas.drawCircle(
      center,
      hubRadius,
      Paint()
        ..color = cardColor
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      hubRadius,
      Paint()
        ..color = guideColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

    final hubValText =
        blurred ? '••%' : '${averagePercentage.toStringAsFixed(1)}%';
    final hubValTp = TextPainter(
      text: TextSpan(
        text: hubValText,
        style: TextStyle(
          fontSize: hubRadius >= 31 ? 15.5 : 13.5,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.35,
          color: labelColor,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final hubSubTp = TextPainter(
      text: TextSpan(
        text: 'avg',
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
          color: secondaryColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final totalHubH = hubValTp.height + hubSubTp.height - 1;
    hubValTp.paint(
      canvas,
      Offset(center.dx - hubValTp.width / 2, center.dy - totalHubH / 2),
    );
    hubSubTp.paint(
      canvas,
      Offset(
        center.dx - hubSubTp.width / 2,
        center.dy - totalHubH / 2 + hubValTp.height - 1,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _PolarPetalPainter old) =>
      old.marks != marks ||
      old.selectedSubjectCode != selectedSubjectCode ||
      old.prevSelectedCode != prevSelectedCode ||
      old.selectProgress != selectProgress ||
      old.bloomProgress != bloomProgress ||
      old.blurred != blurred ||
      old.isDark != isDark ||
      old.hubRadius != hubRadius ||
      old.outerRadius != outerRadius;
}

class _LabelDraft {
  _LabelDraft({
    required this.index,
    required this.midAngle,
    required this.cosA,
    required this.sinA,
    required this.textAlign,
    required this.leaderStart,
    required this.leaderEnd,
    required this.nameTp,
    required this.pctTp,
    required this.rect,
    required this.targetR,
    required this.sectorStart,
    required this.sectorSweep,
  });

  final int index;
  final double midAngle;
  final double cosA;
  final double sinA;
  final TextAlign textAlign;
  final Offset leaderStart;
  final Offset leaderEnd;
  final TextPainter nameTp;
  final TextPainter pctTp;
  Rect rect;
  final double targetR;
  final double sectorStart;
  final double sectorSweep;
}

/// Clean horizontal fallback for degenerate `< 3` subject accounts.
class _CompactPolarFallback extends StatelessWidget {
  const _CompactPolarFallback({
    required this.marks,
    required this.selectedSubjectCode,
    required this.blurred,
    required this.onSelectPetal,
  });

  final List<SubjectMarks> marks;
  final String? selectedSubjectCode;
  final bool blurred;
  final ValueChanged<String> onSelectPetal;

  @override
  Widget build(BuildContext context) {
    final isDark = CuPalette.isDark(context);
    final tickColor = isDark
        ? Colors.white.withValues(alpha: 0.45)
        : Colors.black.withValues(alpha: 0.28);

    return Column(
      children: [
        for (var i = 0; i < marks.length; i++) ...[
          Builder(builder: (_) {
            final m = marks[i];
            final pct = m.percentage.clamp(0.0, 100.0);
            final color = blurred
                ? CuPalette.secondaryFill(context)
                : marksScoreColor(context, pct);
            final selected = m.subjectCode == selectedSubjectCode;
            return InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () {
                HapticFeedback.selectionClick();
                onSelectPetal(m.subjectCode);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                decoration: BoxDecoration(
                  color: selected
                      ? color.withValues(alpha: isDark ? 0.14 : 0.08)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            m.subjectName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: CuPalette.label(context),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          blurred ? '••%' : '${m.percentage.toStringAsFixed(1)}%',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: blurred
                                ? CuPalette.secondaryLabel(context)
                                : color,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    LayoutBuilder(
                      builder: (_, c) => SizedBox(
                        height: 10,
                        width: c.maxWidth,
                        child: Stack(
                          alignment: Alignment.centerLeft,
                          children: [
                            Container(
                              height: 6,
                              width: c.maxWidth,
                              decoration: BoxDecoration(
                                color: CuPalette.secondaryFill(context),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            Container(
                              height: 6,
                              width: c.maxWidth * (blurred ? 0.0 : pct / 100.0),
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                            Positioned(
                              left: (c.maxWidth * 0.80 - 0.7).clamp(0.0, c.maxWidth),
                              top: 0,
                              bottom: 0,
                              child: Container(
                                width: 1.4,
                                decoration: BoxDecoration(
                                  color: tickColor,
                                  borderRadius: BorderRadius.circular(1),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
          if (i < marks.length - 1) const SizedBox(height: 6),
        ],
      ],
    );
  }
}
