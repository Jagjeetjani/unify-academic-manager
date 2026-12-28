import 'package:flutter/material.dart';
import 'package:local_db/local_db.dart';

/// Authentic Apple iOS 26 Human Interface Guidelines color tokens & typography.
/// Supports Light, Dark, and AMOLED grouped surfaces with calibrated system accents.
class CuPalette {
  const CuPalette._();

  // Calibrated Apple System Accents (Light defaults; use context helpers for Dark precision).
  static const Color brand = Color(0xFFFF2D55); // System Pink / Rose
  static const Color brandDark = Color(0xFFFF375F);
  static const Color safe = Color(0xFF34C759); // System Green
  static const Color safeDark = Color(0xFF30D158);
  static const Color warning = Color(0xFFFF9500); // System Orange
  static const Color warningDark = Color(0xFFFF9F0A);
  static const Color danger = Color(0xFFFF3B30); // System Red
  static const Color dangerDark = Color(0xFFFF453A);
  static const Color info = Color(0xFF007AFF); // System Blue
  static const Color infoDark = Color(0xFF0A84FF);
  static const Color indigo = Color(0xFF5856D6); // System Indigo
  static const Color indigoDark = Color(0xFF5E5CE6);
  static const Color lab = Color(0xFFAF52DE); // System Purple
  static const Color labDark = Color(0xFFBF5AF2);
  static const Color tutorial = Color(0xFF30B0C7); // System Teal
  static const Color tutorialDark = Color(0xFF40CBE0);

  // Apple Grouped Surface Neutrals
  static const Color lightCanvas = Color(0xFFF2F2F7);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightSecondaryFill = Color(0xFFE5E5EA);
  static const Color lightSeparator = Color(0x73C6C6C8); // 45% opacity
  static const Color lightCardBorder = Color(0xFFE5E5EA);
  static const Color lightLabel = Color(0xFF000000);
  static const Color lightSecondaryLabel = Color(0xFF6C6C70);
  static const Color lightTertiaryLabel = Color(0xFF8E8E93);

  static const Color darkCanvas = Color(0xFF000000);
  static const Color darkCard = Color(0xFF1C1C1E);
  static const Color amoledCard = Color(0xFF141416);
  static const Color darkSecondaryFill = Color(0xFF2C2C2E);
  static const Color darkActiveThumb = Color(0xFF3A3A3C);
  static const Color darkSeparator = Color(0xA638383A); // 65% opacity
  static const Color darkCardBorder = Color(0xFF2C2C2E);
  static const Color amoledCardBorder = Color(0xFF262629);
  static const Color darkLabel = Color(0xFFFFFFFF);
  static const Color darkSecondaryLabel = Color(0xFF98989F);
  static const Color darkTertiaryLabel = Color(0xFF636366);

  static bool isDark(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark;

  static Color red(BuildContext context) => isDark(context) ? dangerDark : danger;
  static Color orange(BuildContext context) => isDark(context) ? warningDark : warning;
  static Color green(BuildContext context) => isDark(context) ? safeDark : safe;
  static Color blue(BuildContext context) => isDark(context) ? infoDark : info;
  static Color indigoColor(BuildContext context) => isDark(context) ? indigoDark : indigo;
  static Color purple(BuildContext context) => isDark(context) ? labDark : lab;
  static Color pink(BuildContext context) => isDark(context) ? brandDark : brand;
  static Color teal(BuildContext context) => isDark(context) ? tutorialDark : tutorial;

  static Color label(BuildContext context) => isDark(context) ? darkLabel : lightLabel;
  static Color secondaryLabel(BuildContext context) =>
      isDark(context) ? darkSecondaryLabel : lightSecondaryLabel;
  static Color tertiaryLabel(BuildContext context) =>
      isDark(context) ? darkTertiaryLabel : lightTertiaryLabel;
  static Color secondaryFill(BuildContext context) =>
      isDark(context) ? darkSecondaryFill : lightSecondaryFill;
  static Color separator(BuildContext context) =>
      isDark(context) ? darkSeparator : lightSeparator;
  static Color cardBg(BuildContext context) =>
      Theme.of(context).colorScheme.surfaceContainerLow;
  static Color cardBorder(BuildContext context) =>
      Theme.of(context).colorScheme.outlineVariant;

  static Color attendanceColor(double pct, double target, {bool dark = false}) {
    if (pct < target) return dark ? dangerDark : danger;
    if (pct < target + 3) return dark ? warningDark : warning;
    return dark ? safeDark : safe;
  }

  static Color sessionTypeColor(String type, {bool dark = false}) =>
      switch (type.toUpperCase()) {
        'P' => dark ? labDark : lab,
        'T' => dark ? tutorialDark : tutorial,
        _ => dark ? infoDark : info,
      };
}

/// Compact Apple HIG typography helpers with tabular figures for data values.
class CuType {
  const CuType._();

  static const TextStyle largeTitle = TextStyle(
    fontSize: 31,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    height: 1.12,
  );

  static const TextStyle kicker = TextStyle(
    fontSize: 11.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.5,
  );

  static const TextStyle metric = TextStyle(
    fontSize: 26,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.5,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const TextStyle rowTitle = TextStyle(
    fontSize: 15.5,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
  );

  static const TextStyle rowSubtitle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
  );
}

class CuTheme {
  const CuTheme._();

  static ThemeData light() => _build(
        brightness: Brightness.light,
        surface: CuPalette.lightCanvas,
        card: CuPalette.lightCard,
        border: CuPalette.lightCardBorder,
        divider: CuPalette.lightSeparator,
        primary: CuPalette.info,
        onSurface: CuPalette.lightLabel,
        onSurfaceVariant: CuPalette.lightSecondaryLabel,
      );

  static ThemeData dark() => _build(
        brightness: Brightness.dark,
        surface: CuPalette.darkCanvas,
        card: CuPalette.darkCard,
        border: CuPalette.darkCardBorder,
        divider: CuPalette.darkSeparator,
        primary: CuPalette.infoDark,
        onSurface: CuPalette.darkLabel,
        onSurfaceVariant: CuPalette.darkSecondaryLabel,
      );

  static ThemeData amoled() => _build(
        brightness: Brightness.dark,
        surface: CuPalette.darkCanvas,
        card: CuPalette.amoledCard,
        border: CuPalette.amoledCardBorder,
        divider: CuPalette.darkSeparator,
        primary: CuPalette.infoDark,
        onSurface: CuPalette.darkLabel,
        onSurfaceVariant: CuPalette.darkSecondaryLabel,
      );

  static ThemeMode themeModeFor(AppThemeChoice choice) => switch (choice) {
        AppThemeChoice.light => ThemeMode.light,
        AppThemeChoice.dark || AppThemeChoice.amoled => ThemeMode.dark,
        AppThemeChoice.system => ThemeMode.system,
      };

  static ThemeData _build({
    required Brightness brightness,
    required Color surface,
    required Color card,
    required Color border,
    required Color divider,
    required Color primary,
    required Color onSurface,
    required Color onSurfaceVariant,
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
    ).copyWith(
      primary: primary,
      surface: surface,
      surfaceContainerLow: card,
      surfaceContainerHighest: brightness == Brightness.dark
          ? CuPalette.darkSecondaryFill
          : CuPalette.lightSecondaryFill,
      outlineVariant: border,
      onSurface: onSurface,
      onSurfaceVariant: onSurfaceVariant,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: surface,
      dividerColor: divider,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.35,
          color: onSurface,
        ),
        iconTheme: IconThemeData(color: primary),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border, width: 0.5),
        ),
      ),
      dividerTheme: DividerThemeData(color: divider, thickness: 0.6, space: 0.6),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: brightness == Brightness.dark
            ? CuPalette.darkSecondaryFill
            : CuPalette.lightSecondaryFill.withValues(alpha: 0.72),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary.withValues(alpha: 0.55), width: 1),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide(color: border, width: 0.5),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          elevation: 0,
        ),
      ),
    );
  }
}
