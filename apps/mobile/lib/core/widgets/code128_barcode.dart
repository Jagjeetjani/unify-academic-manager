import 'package:flutter/material.dart';

/// Standards-compliant pure-Dart Code-128B vector barcode renderer (zero external deps).
/// Renders crisp pure-black bars on pure-white background with quiet zone.
class Code128Barcode extends StatelessWidget {
  const Code128Barcode({
    super.key,
    required this.data,
    this.height = 56,
    this.quietZoneModules = 10,
  });

  final String data;
  final double height;
  final int quietZoneModules;

  @override
  Widget build(BuildContext context) {
    final modules = _encodeCode128B(data);
    return Container(
      color: Colors.white,
      width: double.infinity,
      height: height,
      child: CustomPaint(
        painter: _Code128Painter(
          modules: modules,
          quietZoneModules: quietZoneModules,
        ),
      ),
    );
  }
}

/// ISO/IEC 15417 Code-128 bar/space widths for symbol values 0..106.
const List<String> _kCode128Patterns = [
  '212222', '222122', '222221', '121223', '121322', '131222', '122213', '122312',
  '132212', '221213', '221312', '231212', '112232', '122132', '122231', '113222',
  '123122', '123221', '223211', '221132', '221231', '213212', '223112', '312131',
  '311222', '321122', '321221', '312212', '322112', '322211', '212123', '212321',
  '232121', '111323', '131123', '131321', '112313', '132113', '132311', '211313',
  '231113', '231311', '112133', '112331', '132131', '113123', '113321', '133121',
  '313121', '211331', '231131', '213113', '213311', '213131', '311123', '311321',
  '331121', '312113', '312311', '332111', '314111', '221411', '431111', '111224',
  '111422', '121124', '121421', '141122', '141221', '112214', '112412', '122114',
  '122411', '142112', '142211', '241211', '221114', '413111', '241112', '134111',
  '111242', '121142', '121241', '114212', '124112', '124211', '411212', '421112',
  '421211', '212141', '214121', '412121', '111143', '111341', '131141', '114113',
  '114311', '411113', '411311', '113141', '114131', '311141', '411131', '211412',
  '211214', '211232', '2331112',
];

List<int> _encodeCode128B(String raw) {
  final sanitized = raw.trim().isEmpty ? 'CUPULSE' : raw.trim();
  const startB = 104;
  final symbols = <int>[startB];
  var checksum = startB;
  var pos = 1;
  for (final codeUnit in sanitized.codeUnits) {
    final val = (codeUnit >= 32 && codeUnit <= 126) ? codeUnit - 32 : 0;
    symbols.add(val);
    checksum += val * pos;
    pos++;
  }
  symbols.add(checksum % 103);
  symbols.add(106); // STOP

  final modules = <int>[];
  for (final sym in symbols) {
    final pattern = _kCode128Patterns[sym];
    for (var i = 0; i < pattern.length; i++) {
      final width = pattern.codeUnitAt(i) - 48;
      final isBar = i.isEven;
      for (var w = 0; w < width; w++) {
        modules.add(isBar ? 1 : 0);
      }
    }
  }
  return modules;
}

class _Code128Painter extends CustomPainter {
  _Code128Painter({
    required this.modules,
    required this.quietZoneModules,
  });

  final List<int> modules;
  final int quietZoneModules;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = Colors.white,
    );
    if (modules.isEmpty) return;

    final totalUnits = modules.length + quietZoneModules * 2;
    final unitW = size.width / totalUnits;
    final barPaint = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;

    var xStart = quietZoneModules;
    var i = 0;
    while (i < modules.length) {
      if (modules[i] == 1) {
        final runStart = i;
        while (i < modules.length && modules[i] == 1) {
          i++;
        }
        final left = (xStart + runStart) * unitW;
        final right = (xStart + i) * unitW;
        canvas.drawRect(
          Rect.fromLTRB(left, 0, right, size.height),
          barPaint,
        );
      } else {
        i++;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Code128Painter old) =>
      old.modules != modules || old.quietZoneModules != quietZoneModules;
}
