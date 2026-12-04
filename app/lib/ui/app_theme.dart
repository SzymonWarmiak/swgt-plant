import 'package:flutter/material.dart';

class AppColors {
  static const ink = Color(0xFF18332D);
  static const muted = Color(0xFF6E817B);
  static const canvas = Color(0xFFF4F7F3);
  static const surface = Color(0xFFFFFFFF);
  static const green = Color(0xFF287A62);
  static const greenDark = Color(0xFF164E3F);
  static const mint = Color(0xFFDFF2E9);
  static const blue = Color(0xFF4D83B7);
  static const amber = Color(0xFFF2A950);
}

class AppTheme {
  static ThemeData get light {
    final scheme = ColorScheme.fromSeed(
      seedColor: AppColors.green,
      brightness: Brightness.light,
      surface: AppColors.surface,
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.canvas,
      fontFamily: 'sans-serif',
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          fontSize: 31,
          height: 1.12,
          fontWeight: FontWeight.w800,
          color: AppColors.ink,
          letterSpacing: -1,
        ),
        headlineSmall: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
          letterSpacing: -0.4,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: AppColors.ink,
        ),
        bodyMedium: TextStyle(fontSize: 14, color: AppColors.muted),
      ),
      cardTheme: const CardThemeData(
        color: AppColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: AppColors.mint,
        height: 72,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }

  static ThemeData get dark {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF65C6A5),
      brightness: Brightness.dark,
      surface: const Color(0xFF18231F),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: const Color(0xFF101714),
      fontFamily: 'sans-serif',
      textTheme: const TextTheme(
        headlineLarge: TextStyle(
          fontSize: 31,
          height: 1.12,
          fontWeight: FontWeight.w800,
          color: Color(0xFFF0F7F3),
          letterSpacing: -1,
        ),
        headlineSmall: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w700,
          color: Color(0xFFF0F7F3),
          letterSpacing: -0.4,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: Color(0xFFF0F7F3),
        ),
        bodyMedium: TextStyle(fontSize: 14, color: Color(0xFFA8BAB3)),
      ),
      cardTheme: const CardThemeData(
        color: Color(0xFF18231F),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Color(0xFF18231F),
        indicatorColor: Color(0xFF294D40),
        height: 72,
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ),
      dividerColor: const Color(0xFF304039),
    );
  }
}
