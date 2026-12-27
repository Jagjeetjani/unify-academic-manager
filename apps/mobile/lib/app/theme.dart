import 'package:flutter/material.dart';
import 'package:local_db/local_db.dart';

/// Cohesive CU Pulse design tokens (CU crimson-coral accent balanced with slate & semantic hues).
class CuPalette {
  const CuPalette._();

  static const Color brand = Color(0xFFE11D48);
  static const Color brandDark = Color(0xFFFB7185);
  static const Color safe = Color(0xFF0D9488);
  static const Color warning = Color(0xFFD97706);
  static const Color danger = Color(0xFFDC2626);
  static const Color info = Color(0xFF2563EB);
  static const Color lab = Color(0xFF7C3AED);
  static const Color tutorial = Color(0xFF0284C7);

  static Color attendanceColor(double pct, double target) {
    if (pct >= target + 5) return safe;
    if (pct >= target) return const Color(0xFF10B981);
    if (pct >= target - 5) return warning;
    return danger;
  }

  static Color sessionTypeColor(String type) => switch (type.toUpperCase()) {
        'P' => lab,
        'T' => tutorial,
        _ => info,
      };
}

class CuTheme {
  const CuTheme._();

  static ThemeData light() => _build(
        brightness: Brightness.light,
        surface: const Color(0xFFF8FAFC),
        card: Colors.white,
        border: const Color(0xFFE2E8F0),
        primary: CuPalette.brand,
      );

  static ThemeData dark() => _build(
        brightness: Brightness.dark,
        surface: const Color(0xFF0B1120),
        card: const Color(0xFF111827),
        border: const Color(0xFF1F2937),
        primary: CuPalette.brandDark,
      );

  static ThemeData amoled() => _build(
        brightness: Brightness.dark,
        surface: Colors.black,
        card: const Color(0xFF0A0A0D),
        border: const Color(0xFF1F1F26),
        primary: CuPalette.brandDark,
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
    required Color primary,
  }) {
    final scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
    ).copyWith(
      primary: primary,
      surface: surface,
      surfaceContainerLow: card,
      outlineVariant: border,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: surface,
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
          color: scheme.onSurface,
        ),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: primary, width: 1.6),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: card,
        indicatorColor: primary.withValues(alpha: 0.14),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        height: 68,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        side: BorderSide(color: border),
      ),
    );
  }
}
