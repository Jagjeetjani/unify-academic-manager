import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:portal_engine/portal_engine.dart';
import '../../../app/theme.dart';
import '../../../core/widgets/shared_widgets.dart';

/// Calibrated academic marks semantic color bands (separate from 75% attendance).
/// - `>= 80%`: Apple System Green
/// - `60% – 79.9%`: Apple System Orange
/// - `< 60%`: Apple System Red
Color marksScoreColor(BuildContext context, double pct) {
  if (pct >= 80.0) return CuPalette.green(context);
  if (pct >= 60.0) return CuPalette.orange(context);
  return CuPalette.red(context);
}

Color _radarAvgColor(BuildContext context, double avgPct) {
  if (avgPct >= 80.0) return CuPalette.green(context);
  if (avgPct >= 65.0) return CuPalette.blue(context);
  if (avgPct >= 50.0) return CuPalette.orange(context);
  return CuPalette.red(context);
}

/// Interactive Apple HIG radar chart card for Academics → Marks.
/// Uses a custom [CustomPainter] for crisp 2-line radial labels, smooth entry
/// animation, and exact tap hit-testing on every vertex/label.
class PerformanceRadarCard extends StatefulWidget {
  const PerformanceRadarCard({
    super.key,
    required this.marks,
    required this.sessionLabel,
    required this.blurred,
    required this.selectedSubjectCode,
    required this.onSelectSubject,
    required this.onViewSubject,
  });

  final List<SubjectMarks> marks;
  final String sessionLabel;
  final bool blurred;
  final String? selectedSubjectCode;
  final ValueChanged<String?> onSelectSubject;
  final ValueChanged<String> onViewSubject;

  @override
  State<PerformanceRadarCard> createState() => _PerformanceRadarCardState();
}

class _PerformanceRadarCardState extends State<PerformanceRadarCard> {
  List<_RadarHitTarget> _lastTargets = const [];

  double _computeWeightedAvg() {
    var totalObt = 0.0;
    var totalMax = 0.0;
    for (final m in widget.marks) {
      totalObt += m.totalObtained;
      totalMax += m.totalMax;
    }
    if (totalMax <= 0) return 0.0;
    return (totalObt / totalMax) * 100.0;
  }

  void _handleTapDown(TapDownDetails details) {
    if (widget.marks.length < 3 || _lastTargets.isEmpty) return;
    final pos = details.localPosition;
    int? hitIdx;
    var bestDist = double.infinity;
    for (var i = 0; i < _lastTargets.length; i++) {
      final t = _lastTargets[i];
      final d = (pos - t.vertex).distance;
      if (d <= 28.0 && d < bestDist) {
        bestDist = d;
        hitIdx = i;
      } else if (t.labelRect.inflate(6).contains(pos)) {
        final ld = (pos - t.labelRect.center).distance;
        if (ld < bestDist) {
          bestDist = ld;
          hitIdx = i;
        }
      }
    }
    HapticFeedback.selectionClick();
    if (hitIdx == null) {
      widget.onSelectSubject(null);
    } else {
      final code = widget.marks[hitIdx].subjectCode;
      widget.onSelectSubject(code == widget.selectedSubjectCode ? null : code);
    }
  }

  @override
  Widget build(BuildContext context) {
    final avgPct = _computeWeightedAvg();
    final avgColor = widget.blurred
        ? CuPalette.secondaryLabel(context)
        : _radarAvgColor(context, avgPct);
    final selected = widget.selectedSubjectCode == null
        ? null
        : widget.marks
            .where((m) => m.subjectCode == widget.selectedSubjectCode)
            .firstOrNull;
    final selectedIdx = selected == null ? -1 : widget.marks.indexOf(selected);
    final isDark = CuPalette.isDark(context);

    return CuGroupedCard(
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Performance Radar',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: CuPalette.label(context),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.marks.length >= 3
                          ? 'Tap points for details'
                          : 'Overall internal assessment',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: CuPalette.secondaryLabel(context),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                alignment: WrapAlignment.end,
                children: [
                  StatusPill(
                    label: widget.blurred
                        ? '•••%'
                        : '${avgPct.toStringAsFixed(1)}% avg',
                    color: avgColor,
                  ),
                  if (widget.sessionLabel.isNotEmpty)
                    StatusPill(
                      label: widget.sessionLabel,
                      color: CuPalette.blue(context),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Radar canvas or clean < 3 subjects horizontal fallback
          if (widget.marks.length < 3)
            _CompactLinearFallback(
              marks: widget.marks,
              blurred: widget.blurred,
              onViewSubject: widget.onViewSubject,
            )
          else
            SizedBox(
              height: 276,
              width: double.infinity,
              child: LayoutBuilder(
                builder: (ctx, constraints) {
                  final size = Size(constraints.maxWidth, constraints.maxHeight);
                  return TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0.0, end: 1.0),
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.easeOutCubic,
                    builder: (_, anim, __) {
                      final labels = [
                        for (final m in widget.marks) _shortRadarLabel(m),
                      ];
                      final values = [
                        for (final m in widget.marks)
                          widget.blurred
                              ? 0.0
                              : (m.percentage / 100.0).clamp(0.0, 1.0),
                      ];
                      final painter = _PerformanceRadarPainter(
                        labels: labels,
                        percentages: [
                          for (final m in widget.marks) m.percentage,
                        ],
                        values: values,
                        animation: anim,
                        selectedIndex: selectedIdx,
                        blurred: widget.blurred,
                        isDark: isDark,
                        primaryColor: CuPalette.green(context),
                        accentColor: selected == null
                            ? CuPalette.green(context)
                            : marksScoreColor(context, selected.percentage),
                        gridColor: CuPalette.separator(context),
                        labelColor: CuPalette.secondaryLabel(context),
                        valueColor: CuPalette.label(context),
                      );
                      _lastTargets = painter.computeTargets(size);
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTapDown: _handleTapDown,
                        child: CustomPaint(size: size, painter: painter),
                      );
                    },
                  );
                },
              ),
            ),

          // Interactive detail strip when a vertex is selected
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            child: selected == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(12, 9, 8, 9),
                      decoration: BoxDecoration(
                        color: CuPalette.secondaryFill(context)
                            .withValues(alpha: isDark ? 0.8 : 0.65),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: widget.blurred
                                  ? CuPalette.secondaryLabel(context)
                                  : marksScoreColor(context, selected.percentage),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Text(
                              '${selected.subjectName} (${selected.subjectCode}) • '
                              '${widget.blurred ? "••%" : "${selected.percentage.toStringAsFixed(1)}%"} • '
                              '${selected.components.length} exam${selected.components.length == 1 ? "" : "s"}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: CuPalette.label(context),
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 10),
                            ),
                            onPressed: () =>
                                widget.onViewSubject(selected.subjectCode),
                            child: const Text(
                              'View',
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _CompactLinearFallback extends StatelessWidget {
  const _CompactLinearFallback({
    required this.marks,
    required this.blurred,
    required this.onViewSubject,
  });

  final List<SubjectMarks> marks;
  final bool blurred;
  final ValueChanged<String> onViewSubject;

  @override
  Widget build(BuildContext context) => Column(
        children: [
          for (final m in marks)
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () => onViewSubject(m.subjectCode),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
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
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          blurred
                              ? '••%'
                              : '${m.percentage.toStringAsFixed(0)}%',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: blurred
                                ? CuPalette.secondaryLabel(context)
                                : marksScoreColor(context, m.percentage),
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    CuSlimProgressBar(
                      progress: blurred ? 0 : m.percentage / 100.0,
                      color: blurred
                          ? CuPalette.secondaryFill(context)
                          : marksScoreColor(context, m.percentage),
                      height: 6,
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
}

class _RadarHitTarget {
  const _RadarHitTarget({required this.vertex, required this.labelRect});
  final Offset vertex;
  final Rect labelRect;
}

class _PerformanceRadarPainter extends CustomPainter {
  _PerformanceRadarPainter({
    required this.labels,
    required this.percentages,
    required this.values,
    required this.animation,
    required this.selectedIndex,
    required this.blurred,
    required this.isDark,
    required this.primaryColor,
    required this.accentColor,
    required this.gridColor,
    required this.labelColor,
    required this.valueColor,
  });

  final List<String> labels;
  final List<double> percentages;
  final List<double> values;
  final double animation;
  final int selectedIndex;
  final bool blurred;
  final bool isDark;
  final Color primaryColor;
  final Color accentColor;
  final Color gridColor;
  final Color labelColor;
  final Color valueColor;

  static const int _rings = 4;

  Offset _center(Size size) => Offset(size.width / 2, size.height / 2);

  double _radius(Size size) =>
      math.max(48.0, math.min(size.width - 132, size.height - 96) / 2);

  double _angleFor(int i, int n) => -math.pi / 2 + (2 * math.pi * i) / n;

  List<_RadarHitTarget> computeTargets(Size size) {
    final n = values.length;
    if (n < 3) return const [];
    final c = _center(size);
    final r = _radius(size);
    final targets = <_RadarHitTarget>[];
    for (var i = 0; i < n; i++) {
      final a = _angleFor(i, n);
      final vx = c.dx + math.cos(a) * r * values[i];
      final vy = c.dy + math.sin(a) * r * values[i];
      final lx = c.dx + math.cos(a) * (r + 24);
      final ly = c.dy + math.sin(a) * (r + 22);
      targets.add(_RadarHitTarget(
        vertex: Offset(vx, vy),
        labelRect: Rect.fromCenter(center: Offset(lx, ly), width: 64, height: 32),
      ));
    }
    return targets;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = values.length;
    if (n < 3) return;
    final c = _center(size);
    final r = _radius(size);

    final ringPaint = Paint()
      ..color = gridColor.withValues(alpha: isDark ? 0.35 : 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    // 4 concentric polygonal grid rings (25%, 50%, 75%, 100%)
    for (var ring = 1; ring <= _rings; ring++) {
      final rr = r * (ring / _rings);
      final path = Path();
      for (var i = 0; i < n; i++) {
        final a = _angleFor(i, n);
        final pt = Offset(c.dx + math.cos(a) * rr, c.dy + math.sin(a) * rr);
        if (i == 0) {
          path.moveTo(pt.dx, pt.dy);
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      path.close();
      canvas.drawPath(path, ringPaint);
    }

    // Radial spokes
    for (var i = 0; i < n; i++) {
      final a = _angleFor(i, n);
      final outer = Offset(c.dx + math.cos(a) * r, c.dy + math.sin(a) * r);
      canvas.drawLine(c, outer, ringPaint);
    }

    // Animated data polygon
    final pts = <Offset>[];
    final poly = Path();
    for (var i = 0; i < n; i++) {
      final a = _angleFor(i, n);
      final mag = r * (values[i] * animation).clamp(0.0, 1.0);
      final pt = Offset(c.dx + math.cos(a) * mag, c.dy + math.sin(a) * mag);
      pts.add(pt);
      if (i == 0) {
        poly.moveTo(pt.dx, pt.dy);
      } else {
        poly.lineTo(pt.dx, pt.dy);
      }
    }
    poly.close();

    final fillPaint = Paint()
      ..color = primaryColor.withValues(alpha: isDark ? 0.16 : 0.14)
      ..style = PaintingStyle.fill;
    final strokePaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(poly, fillPaint);
    canvas.drawPath(poly, strokePaint);

    // Vertex dots (plus glowing ringed active dot)
    for (var i = 0; i < n; i++) {
      final isSel = i == selectedIndex;
      if (isSel) {
        canvas.drawCircle(
          pts[i],
          11,
          Paint()..color = accentColor.withValues(alpha: 0.24),
        );
        canvas.drawCircle(
          pts[i],
          6.5,
          Paint()..color = accentColor,
        );
        canvas.drawCircle(
          pts[i],
          3.0,
          Paint()..color = isDark ? const Color(0xFF1C1C1E) : Colors.white,
        );
      } else {
        canvas.drawCircle(pts[i], 4.5, Paint()..color = primaryColor);
        canvas.drawCircle(
          pts[i],
          2.0,
          Paint()..color = isDark ? const Color(0xFF1C1C1E) : Colors.white,
        );
      }
    }

    // 2-line perimeter labels radially positioned outside outer ring
    for (var i = 0; i < n; i++) {
      final a = _angleFor(i, n);
      final cosA = math.cos(a);
      final sinA = math.sin(a);
      final isSel = i == selectedIndex;
      final pctText = blurred ? '••%' : '${percentages[i].round()}%';

      final tp = TextPainter(
        textAlign: cosA.abs() < 0.22
            ? TextAlign.center
            : (cosA > 0 ? TextAlign.left : TextAlign.right),
        textDirection: TextDirection.ltr,
        maxLines: 2,
        text: TextSpan(
          children: [
            TextSpan(
              text: '${labels[i]}\n',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: isSel ? FontWeight.w700 : FontWeight.w500,
                color: isSel ? valueColor : labelColor,
                height: 1.15,
              ),
            ),
            TextSpan(
              text: pctText,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: isSel ? accentColor : valueColor,
                fontFeatures: const [FontFeature.tabularFigures()],
                height: 1.2,
              ),
            ),
          ],
        ),
      )..layout(maxWidth: 64);

      final anchorX = c.dx + cosA * (r + 12);
      final anchorY = c.dy + sinA * (r + 12);

      double dx;
      if (cosA.abs() < 0.22) {
        dx = anchorX - tp.width / 2;
      } else if (cosA > 0) {
        dx = anchorX;
      } else {
        dx = anchorX - tp.width;
      }

      double dy;
      if (sinA < -0.55) {
        dy = anchorY - tp.height;
      } else if (sinA > 0.55) {
        dy = anchorY;
      } else {
        dy = anchorY - tp.height / 2;
      }

      dx = dx.clamp(0.0, math.max(0.0, size.width - tp.width));
      dy = dy.clamp(0.0, math.max(0.0, size.height - tp.height));
      tp.paint(canvas, Offset(dx, dy));
    }
  }

  @override
  bool shouldRepaint(covariant _PerformanceRadarPainter old) =>
      old.animation != animation ||
      old.selectedIndex != selectedIndex ||
      old.blurred != blurred ||
      old.isDark != isDark ||
      old.values.length != values.length;
}

String _shortRadarLabel(SubjectMarks m) {
  final raw = m.subjectName.trim();
  final low = raw.toLowerCase();
  const known = {
    'object oriented programming': 'OOP',
    'database management systems': 'DBMS',
    'operating systems': 'OS',
    'operating systems lab': 'OS Lab',
    'computer networks': 'Networks',
    'design & analysis of algorithms': 'DAA',
    'design and analysis of algorithms': 'DAA',
    'data structures': 'DSA',
    'software engineering': 'SE',
    'machine learning': 'ML',
    'artificial intelligence': 'AI',
    'compiler design': 'Compiler',
    'cloud architecture': 'Cloud',
    'distributed systems': 'Dist Sys',
    'probability & statistics': 'Probab..',
    'probability and statistics': 'Probab..',
    'entrepreneurship': 'Entrep..',
  };
  for (final e in known.entries) {
    if (low == e.key || low.startsWith('${e.key} ')) return e.value;
  }
  if (low.contains('soft skill')) return 'Soft Sk..';
  if (low.contains('research')) return 'Research';
  if (low.contains('entrepreneur')) return 'Entrep..';
  if (low.contains('probab')) return 'Probab..';
  if (raw.length <= 8) return raw;
  final words = raw
      .split(RegExp(r'[\s&-]+'))
      .where((w) => w.length > 1)
      .toList();
  if (words.isEmpty) return m.subjectCode;
  final first = words.first;
  if (first.length <= 8) return first;
  return '${first.substring(0, 6)}..';
}
