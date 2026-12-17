import 'package:material_ui/material_ui.dart';

class ArcadeColors {
  ArcadeColors._();

  static const Color primaryBlue = Color(0xFF2563EB);
  static const Color coral = Color(0xFFE11D48);
  static const Color red = Color(0xFFDC2626);
  static const Color emerald = Color(0xFF059669);
  static const Color amber = Color(0xFFD97706);
  static const Color sunnyYellow = Color(0xFFFACC15);
  static const Color indigo = Color(0xFF4F46E5);

  static const Color woodLight = Color(0xFFF3E3CE);
  static const Color woodDark = Color(0xFF8C5A3C);
  static const Color woodFrame = Color(0xFF5C3A21);
  static const Color waterLight = Color(0xFFDBEAFE);
  static const Color waterBorder = Color(0xFF93C5FD);
}

class AppPalette {
  final bool isDark;
  final Color bgCanvas;
  final Color bgSurface;
  final Color bgSubtle;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color shadow;

  const AppPalette({
    required this.isDark,
    required this.bgCanvas,
    required this.bgSurface,
    required this.bgSubtle,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.shadow,
  });

  static const AppPalette light = AppPalette(
    isDark: false,
    bgCanvas: Color(0xFFF5F7FB),
    bgSurface: Color(0xFFFFFFFF),
    bgSubtle: Color(0xFFEEF2F8),
    border: Color(0xFFDCE3EE),
    textPrimary: Color(0xFF131B2E),
    textSecondary: Color(0xFF5A6780),
    shadow: Color(0x140F172A),
  );

  static const AppPalette dark = AppPalette(
    isDark: true,
    bgCanvas: Color(0xFF0F172A),
    bgSurface: Color(0xFF1E293B),
    bgSubtle: Color(0xFF27354F),
    border: Color(0xFF334155),
    textPrimary: Color(0xFFF8FAFC),
    textSecondary: Color(0xFF94A3B8),
    shadow: Color(0x40000000),
  );
}

class AppTheme {
  AppTheme._();

  static AppPalette paletteOf(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? AppPalette.dark : AppPalette.light;
  }

  static TextStyle heading({
    double fontSize = 20,
    Color? color,
    FontWeight fontWeight = FontWeight.w800,
    double height = 1.22,
  }) {
    return TextStyle(
      fontFamily: 'Poppins',
      fontSize: fontSize,
      color: color,
      fontWeight: fontWeight,
      height: height,
      letterSpacing: -0.3,
    );
  }

  static TextStyle title({
    double fontSize = 15,
    Color? color,
    FontWeight fontWeight = FontWeight.w700,
    double height = 1.25,
  }) {
    return TextStyle(
      fontFamily: 'Poppins',
      fontSize: fontSize,
      color: color,
      fontWeight: fontWeight,
      height: height,
    );
  }

  static TextStyle body({
    double fontSize = 13,
    Color? color,
    FontWeight fontWeight = FontWeight.w500,
    double height = 1.35,
  }) {
    return TextStyle(
      fontFamily: 'Poppins',
      fontSize: fontSize,
      color: color,
      fontWeight: fontWeight,
      height: height,
    );
  }

  static TextStyle label({
    double fontSize = 12,
    Color? color,
    FontWeight fontWeight = FontWeight.w600,
  }) {
    return TextStyle(
      fontFamily: 'Poppins',
      fontSize: fontSize,
      color: color,
      fontWeight: fontWeight,
    );
  }

  static TextStyle caption({
    double fontSize = 11,
    Color? color,
    FontWeight fontWeight = FontWeight.w500,
  }) {
    return TextStyle(
      fontFamily: 'Poppins',
      fontSize: fontSize,
      color: color,
      fontWeight: fontWeight,
    );
  }

  static ThemeData get lightTheme => _buildTheme(AppPalette.light);
  static ThemeData get darkTheme => _buildTheme(AppPalette.dark);

  static ThemeData _buildTheme(AppPalette palette) {
    final base = palette.isDark
        ? ThemeData.dark(useMaterial3: true)
        : ThemeData.light(useMaterial3: true);

    return base.copyWith(
      scaffoldBackgroundColor: palette.bgCanvas,
      canvasColor: palette.bgSurface,
      colorScheme: ColorScheme(
        brightness: palette.isDark ? Brightness.dark : Brightness.light,
        primary: ArcadeColors.primaryBlue,
        onPrimary: Colors.white,
        secondary: ArcadeColors.coral,
        onSecondary: Colors.white,
        tertiary: ArcadeColors.emerald,
        onTertiary: Colors.white,
        error: ArcadeColors.red,
        onError: Colors.white,
        surface: palette.bgSurface,
        onSurface: palette.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: palette.bgSurface,
        foregroundColor: palette.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: heading(fontSize: 17, color: palette.textPrimary),
        shape: Border(
          bottom: BorderSide(color: palette.border, width: 1),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.bgSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: palette.border, width: 1),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: palette.isDark
            ? const Color(0xFF334155)
            : const Color(0xFF1E293B),
        contentTextStyle: label(fontSize: 13, color: Colors.white),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.bgSubtle,
        hintStyle: body(fontSize: 13, color: palette.textSecondary),
        labelStyle: label(fontSize: 13, color: ArcadeColors.primaryBlue),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: palette.border, width: 1.2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: ArcadeColors.primaryBlue, width: 1.8),
        ),
      ),
      textTheme: base.textTheme.apply(
        fontFamily: 'Poppins',
        bodyColor: palette.textPrimary,
        displayColor: palette.textPrimary,
      ),
    );
  }
}
