import 'dart:math' as math;
import 'dart:typed_data';
import 'package:image/image.dart' as img;
import 'cuims_captcha_templates.dart';

/// Result returned by [CuimsCaptchaOcr.solve].
class CaptchaOcrResult {
  const CaptchaOcrResult({
    required this.text,
    required this.confidence,
    required this.perCharConfidences,
    required this.elapsedMs,
  });

  final String text;
  /// Minimum per-character IoU score (conservative confidence gate).
  final double confidence;
  final List<double> perCharConfidences;
  final int elapsedMs;

  bool get isEmpty => text.isEmpty;

  factory CaptchaOcrResult.empty(int elapsedMs) => CaptchaOcrResult(
        text: '',
        confidence: 0.0,
        perCharConfidences: const [],
        elapsedMs: elapsedMs,
      );
}

/// Zero-dependency pure-Dart offline CAPTCHA recognizer tailored for CUIMS
/// (`100x30` monospaced Courier New Bold, `maxRGB < 95` + valley split +
/// baseline-aligned `14x18` bitwise IoU template matching).
class CuimsCaptchaOcr {
  const CuimsCaptchaOcr._();

  /// Default minimum confidence required before attempting silent auto-submit.
  /// Pure-Dart calibration scored 20/20 (100%) exact with min per-glyph IoU 0.701.
  static const double defaultAutoSubmitThreshold = 0.72;
  static const int _maxRgbThreshold = 95;
  static const int _minComponentArea = 8;

  static int _popcount14(int v) {
    var x = v & 0x3FFF;
    var c = 0;
    while (x != 0) {
      x &= x - 1;
      c++;
    }
    return c;
  }

  static final List<int> _templateAreas = [
    for (final rows in kCuimsGlyphRows)
      rows.fold<int>(0, (sum, r) => sum + _popcount14(r)),
  ];

  static CaptchaOcrResult solve(Uint8List imageBytes) {
    final sw = Stopwatch()..start();
    if (imageBytes.isEmpty) {
      return CaptchaOcrResult.empty(sw.elapsedMilliseconds);
    }
    img.Image? decoded;
    try {
      decoded = img.decodeImage(imageBytes);
    } catch (_) {
      return CaptchaOcrResult.empty(sw.elapsedMilliseconds);
    }
    if (decoded == null || decoded.width < 12 || decoded.height < 12) {
      return CaptchaOcrResult.empty(sw.elapsedMilliseconds);
    }

    final mask = _binarizeAndClean(decoded);
    final boxes = _segment(mask, decoded.width, decoded.height);
    if (boxes.isEmpty) {
      return CaptchaOcrResult.empty(sw.elapsedMilliseconds);
    }

    final buf = StringBuffer();
    final confs = <double>[];
    for (final box in boxes) {
      final glyphRows = _normalizeBaseline(mask, decoded.width, decoded.height, box);
      final match = _matchBestGlyph(glyphRows);
      buf.write(match.$1);
      confs.add(match.$2);
    }
    final minConf = confs.reduce(math.min);
    sw.stop();
    return CaptchaOcrResult(
      text: buf.toString(),
      confidence: minConf,
      perCharConfidences: List.unmodifiable(confs),
      elapsedMs: sw.elapsedMilliseconds,
    );
  }

  static Uint8List _binarizeAndClean(img.Image image) {
    final w = image.width;
    final h = image.height;
    final raw = Uint8List(w * h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final px = image.getPixel(x, y);
        final maxC = math.max(px.r.toInt(), math.max(px.g.toInt(), px.b.toInt()));
        if (maxC < _maxRgbThreshold) {
          raw[y * w + x] = 1;
        }
      }
    }

    // 4-connected component filter: drop isolated specks < _minComponentArea.
    final visited = Uint8List(w * h);
    final cleaned = Uint8List(w * h);
    final stackX = <int>[];
    final stackY = <int>[];
    final pts = <int>[];

    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        final idx = y * w + x;
        if (raw[idx] == 0 || visited[idx] != 0) continue;
        visited[idx] = 1;
        stackX
          ..clear()
          ..add(x);
        stackY
          ..clear()
          ..add(y);
        pts
          ..clear()
          ..add(idx);

        while (stackX.isNotEmpty) {
          final cx = stackX.removeLast();
          final cy = stackY.removeLast();
          if (cx > 0) {
            final ni = cy * w + (cx - 1);
            if (raw[ni] != 0 && visited[ni] == 0) {
              visited[ni] = 1;
              stackX.add(cx - 1);
              stackY.add(cy);
              pts.add(ni);
            }
          }
          if (cx + 1 < w) {
            final ni = cy * w + (cx + 1);
            if (raw[ni] != 0 && visited[ni] == 0) {
              visited[ni] = 1;
              stackX.add(cx + 1);
              stackY.add(cy);
              pts.add(ni);
            }
          }
          if (cy > 0) {
            final ni = (cy - 1) * w + cx;
            if (raw[ni] != 0 && visited[ni] == 0) {
              visited[ni] = 1;
              stackX.add(cx);
              stackY.add(cy - 1);
              pts.add(ni);
            }
          }
          if (cy + 1 < h) {
            final ni = (cy + 1) * w + cx;
            if (raw[ni] != 0 && visited[ni] == 0) {
              visited[ni] = 1;
              stackX.add(cx);
              stackY.add(cy + 1);
              pts.add(ni);
            }
          }
        }
        if (pts.length >= _minComponentArea) {
          for (final p in pts) {
            cleaned[p] = 1;
          }
        }
      }
    }
    return cleaned;
  }

  static List<(int x0, int y0, int x1, int y1)> _segment(
    Uint8List mask,
    int w,
    int h,
  ) {
    final col = List<int>.filled(w, 0);
    for (var y = 0; y < h; y++) {
      final rowOff = y * w;
      for (var x = 0; x < w; x++) {
        col[x] += mask[rowOff + x];
      }
    }

    final spans = <(int, int)>[];
    var x = 0;
    while (x < w) {
      if (col[x] == 0) {
        x++;
        continue;
      }
      final x0 = x;
      while (x < w && col[x] > 0) {
        x++;
      }
      spans.add((x0, x - 1));
    }

    // Split touching characters at the lowest-density column valley.
    final splitSpans = <(int, int)>[];
    void pushSpan(int x0, int x1) {
      final sw = x1 - x0 + 1;
      if (sw >= 18) {
        final lo = x0 + sw ~/ 3;
        final hi = x1 - sw ~/ 3;
        var bestX = lo;
        var bestVal = col[lo];
        for (var cx = lo + 1; cx <= hi; cx++) {
          if (col[cx] < bestVal) {
            bestVal = col[cx];
            bestX = cx;
          }
        }
        if (bestX - 1 >= x0) pushSpan(x0, bestX - 1);
        if (bestX + 1 <= x1) pushSpan(bestX + 1, x1);
      } else if (sw >= 3) {
        splitSpans.add((x0, x1));
      }
    }

    for (final (x0, x1) in spans) {
      pushSpan(x0, x1);
    }

    final boxes = <(int, int, int, int)>[];
    for (final (x0, x1) in splitSpans) {
      var minY = h;
      var maxY = -1;
      for (var y = 0; y < h; y++) {
        final rowOff = y * w;
        for (var cx = x0; cx <= x1; cx++) {
          if (mask[rowOff + cx] != 0) {
            if (y < minY) minY = y;
            if (y > maxY) maxY = y;
            break;
          }
        }
      }
      if (maxY >= minY) {
        boxes.add((x0, minY, x1, maxY));
      }
    }
    return boxes;
  }

  static List<int> _normalizeBaseline(
    Uint8List mask,
    int w,
    int h,
    (int x0, int y0, int x1, int y1) box,
  ) {
    final (x0, y0, x1, y1) = box;
    final cw = x1 - x0 + 1;
    final ch = y1 - y0 + 1;
    final dx = (kCuimsGlyphWidth - cw) ~/ 2;
    final rows = List<int>.filled(kCuimsGlyphHeight, 0);

    for (var cy = 0; cy < ch; cy++) {
      final ty = (y0 + cy) - kCuimsRefTopY;
      if (ty < 0 || ty >= kCuimsGlyphHeight) continue;
      final srcOff = (y0 + cy) * w;
      var bits = 0;
      for (var cx = 0; cx < cw; cx++) {
        final tx = dx + cx;
        if (tx >= 0 && tx < kCuimsGlyphWidth && mask[srcOff + x0 + cx] != 0) {
          bits |= (1 << tx);
        }
      }
      rows[ty] = bits;
    }
    return rows;
  }

  static (String, double) _matchBestGlyph(List<int> glyphRows) {
    var bestIdx = 0;
    var bestScore = -1.0;

    // Precompute shifted glyph bitmasks for (-1..+1, -1..+1) kerning/baseline tolerance.
    final shifted = <List<int>>[];
    final shiftedAreas = <int>[];
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        final sRows = List<int>.filled(kCuimsGlyphHeight, 0);
        var area = 0;
        for (var y = 0; y < kCuimsGlyphHeight; y++) {
          final sy = y - dy;
          if (sy < 0 || sy >= kCuimsGlyphHeight) continue;
          final src = glyphRows[sy];
          final shiftedRow =
              dx == 0 ? src : (dx > 0 ? ((src << dx) & 0x3FFF) : (src >> -dx));
          sRows[y] = shiftedRow;
          area += _popcount14(shiftedRow);
        }
        shifted.add(sRows);
        shiftedAreas.add(area);
      }
    }

    for (var i = 0; i < kCuimsGlyphRows.length; i++) {
      final tmpl = kCuimsGlyphRows[i];
      final tArea = _templateAreas[i];
      for (var s = 0; s < shifted.length; s++) {
        final g = shifted[s];
        var inter = 0;
        for (var y = 0; y < kCuimsGlyphHeight; y++) {
          inter += _popcount14(g[y] & tmpl[y]);
        }
        final union = shiftedAreas[s] + tArea - inter;
        if (union <= 0) continue;
        final score = inter / union;
        if (score > bestScore) {
          bestScore = score;
          bestIdx = i;
        }
      }
    }
    return (kCuimsCaptchaCharset[bestIdx], bestScore < 0 ? 0.0 : bestScore);
  }
}
