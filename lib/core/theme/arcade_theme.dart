import 'package:material_ui/material_ui.dart';

class ArcadeColors {
  ArcadeColors._();

  static const Color bgVoid = Color(0xFF070812);
  static const Color bgPanel = Color(0xFF101326);
  static const Color bgCard = Color(0xFF171C38);
  static const Color bgSurface = Color(0xFF1E2547);

  static const Color cyan = Color(0xFF00F0FF);
  static const Color magenta = Color(0xFFFF2A85);
  static const Color amber = Color(0xFFFFB800);
  static const Color green = Color(0xFF39FF14);
  static const Color red = Color(0xFFFF3B30);
  static const Color purple = Color(0xFFD08BFF);

  static const Color textPrimary = Color(0xFFF0F6FF);
  static const Color textMuted = Color(0xFF8B9BB8);
  static const Color borderSubtle = Color(0xFF28325C);
}

class ArcadeTheme {
  ArcadeTheme._();

  static TextStyle pixelTitle({
    double fontSize = 16,
    Color color = ArcadeColors.textPrimary,
    double letterSpacing = 1.4,
    double height = 1.35,
  }) {
    return TextStyle(
      fontFamily: 'PressStart2P',
      fontSize: fontSize,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
    );
  }

  static TextStyle pixelLabel({
    double fontSize = 13,
    Color color = ArcadeColors.textPrimary,
    FontWeight fontWeight = FontWeight.w600,
    double letterSpacing = 0.8,
  }) {
    return TextStyle(
      fontFamily: 'Silkscreen',
      fontSize: fontSize,
      color: color,
      fontWeight: fontWeight,
      letterSpacing: letterSpacing,
    );
  }

  static TextStyle terminalMono({
    double fontSize = 18,
    Color color = ArcadeColors.textPrimary,
    double height = 1.2,
  }) {
    return TextStyle(
      fontFamily: 'VT323',
      fontSize: fontSize,
      color: color,
      height: height,
      letterSpacing: 0.5,
    );
  }

  static ThemeData get darkTheme {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: ArcadeColors.bgVoid,
      canvasColor: ArcadeColors.bgPanel,
      colorScheme: const ColorScheme.dark(
        primary: ArcadeColors.cyan,
        secondary: ArcadeColors.magenta,
        tertiary: ArcadeColors.amber,
        surface: ArcadeColors.bgPanel,
        error: ArcadeColors.red,
        onPrimary: ArcadeColors.bgVoid,
        onSecondary: ArcadeColors.textPrimary,
        onSurface: ArcadeColors.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: ArcadeColors.bgPanel,
        foregroundColor: ArcadeColors.textPrimary,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: pixelTitle(fontSize: 13, color: ArcadeColors.cyan),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: ArcadeColors.bgPanel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: ArcadeColors.cyan, width: 1.5),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ArcadeColors.bgCard,
        contentTextStyle: pixelLabel(fontSize: 12, color: ArcadeColors.textPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: const BorderSide(color: ArcadeColors.cyan, width: 1.2),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: ArcadeColors.bgVoid,
        hintStyle: terminalMono(fontSize: 18, color: ArcadeColors.textMuted),
        labelStyle: pixelLabel(fontSize: 12, color: ArcadeColors.cyan),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: ArcadeColors.borderSubtle, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: ArcadeColors.cyan, width: 1.8),
        ),
      ),
      textTheme: base.textTheme.copyWith(
        headlineMedium: pixelTitle(fontSize: 18),
        titleLarge: pixelTitle(fontSize: 14),
        titleMedium: pixelLabel(fontSize: 14),
        bodyLarge: pixelLabel(fontSize: 13),
        bodyMedium: pixelLabel(fontSize: 12, color: ArcadeColors.textMuted),
        labelLarge: pixelLabel(fontSize: 12, color: ArcadeColors.cyan),
      ),
    );
  }
}
