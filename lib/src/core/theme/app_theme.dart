import 'package:flutter/material.dart';

class AppTheme {
  /// Tajawal — the same formal Arabic typeface used across the approved
  /// reference designs. Applied app-wide via [ThemeData.fontFamily] (inline
  /// TextStyles without an explicit family inherit it automatically).
  ///
  /// Bundled in pubspec.yaml rather than fetched by the google_fonts package.
  /// That package downloaded the .ttf on first launch, so the app opened in the
  /// system font and then visibly reflowed when the download finished — and on
  /// a device with no connection the designed Arabic font never appeared at
  /// all. A bundled family is available on the very first frame, always.
  static const String _fontFamily = 'Tajawal';
  // ── Light Theme (المستخدم في الشاشات البيضاء الحالية) ──
  static ThemeData get lightTheme {
    return ThemeData(
      brightness: Brightness.light,
      fontFamily: _fontFamily,
      scaffoldBackgroundColor: const Color(0xFFF5F5F7),
      primaryColor: const Color(0xFF1C1C1E),
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF1C1C1E),
        secondary: Color(0xFF007AFF),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: Color(0xFF1C1C1E)),
        titleTextStyle: TextStyle(
          fontFamily: _fontFamily,
          color: const Color(0xFF1C1C1E),
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF1C1C1E),
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(vertical: 16),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE5E5EA)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFE5E5EA)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF007AFF), width: 1.5),
        ),
      ),
      // fontFamily above already applies Tajawal to every style in the theme,
      // so these only need to carry colour.
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: Color(0xFF1C1C1E)),
        bodyMedium: TextStyle(color: Color(0xFF3A3A3C)),
        bodySmall: TextStyle(color: Color(0xFF6E6E73)),
      ),
      // Smooth, consistent page transitions on every platform (fade + gentle
      // rise) — used by MaterialPageRoute pushes and any default routes, so
      // navigation feels polished and never shows the slow default animation.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
      // Unified base look for EVERY snackbar in the app: an elegant dark
      // floating card with rounded corners and white text. Messages routed
      // through AppSnackbar add a colored type icon on top of this; plain
      // snackbars still inherit this consistent style automatically.
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF1C1C1E),
        contentTextStyle: TextStyle(
          fontFamily: _fontFamily,
          color: Colors.white,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        actionTextColor: const Color(0xFF34C759),
        elevation: 8,
        insetPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
    );
  }

  // ── Dark Theme ──
  static ThemeData get darkTheme {
    return ThemeData(
      brightness: Brightness.dark,
      fontFamily: _fontFamily,
      primaryColor: Colors.white,
      scaffoldBackgroundColor: const Color(0xFF000000), // Pure black
      colorScheme: const ColorScheme.dark(
        primary: Colors.white,
        secondary: Color(0xFF0A84FF), // iOS dark blue
        surface: Color(0xFF1C1C1E), // Dark gray for cards
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: const Color(0xFF000000),
        elevation: 0,
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white),
        titleTextStyle: TextStyle(
          fontFamily: _fontFamily,
          color: Colors.white,
          fontSize: 17,
          fontWeight: FontWeight.w600,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          padding: const EdgeInsets.symmetric(vertical: 16),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF1C1C1E),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF38383A)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF38383A)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF0A84FF), width: 1.5),
        ),
      ),
      textTheme: const TextTheme(
        bodyLarge: TextStyle(color: Colors.white),
        bodyMedium: TextStyle(color: Color(0xFFEBEBF5)),
        bodySmall: TextStyle(color: Color(0xFF8E8E93)),
      ),
    );
  }
}
