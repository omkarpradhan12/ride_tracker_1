import 'package:flutter/material.dart';

/// Unified dark motorcycle cockpit design tokens.
class SwiftTheme {
  SwiftTheme._();

  static const Color bgBase = Color(0xFF07080A);
  static const Color surface = Color(0xFF111318);
  static const Color surfaceCard = Color(0xFF16181F);
  static const Color surfaceElevated = Color(0xFF1E212A);
  static Color _accent = const Color(0xFF00D2FF);
  static Color get accent => _accent;
  static Color get borderAccent => _accent.withValues(alpha: 0.28);

  static const Color cyan = Colors.cyanAccent;
  static const Color green = Colors.greenAccent;
  static const Color warning = Colors.amberAccent;
  static const Color danger = Colors.redAccent;
  static const Color borderSubtle = Color(0x18FFFFFF);
  static const Color textMuted = Colors.white54;
  static const Color textSubtle = Colors.white38;

  static void setAccent(Color color) {
    _accent = color;
  }

  static BoxDecoration cardDecoration({
    Color color = surfaceCard,
    Color borderColor = borderSubtle,
    double radius = 18,
  }) {
    return BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: borderColor),
    );
  }

  static TextStyle tabular(TextStyle base) {
    return base.copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static ThemeData buildTheme() {
    return ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgBase,
      colorScheme: ColorScheme.dark(
        primary: accent,
        secondary: const Color(0xFF00E676),
        surface: surface,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: surfaceElevated,
        contentTextStyle: const TextStyle(color: Colors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
