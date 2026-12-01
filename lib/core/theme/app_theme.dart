import 'package:flutter/material.dart';

class AppTheme {
  static ThemeData darkStudioTheme() {
    const surfaceBg = Color(0xFF0E1116);
    const cardBg = Color(0xFF171C24);
    const accentCyan = Color(0xFF00E5FF);
    const accentAmber = Color(0xFFFFB300);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: surfaceBg,
      colorScheme: const ColorScheme.dark(
        primary: accentCyan,
        secondary: accentAmber,
        surface: cardBg,
        onSurface: Color(0xFFE6EDF3),
      ),
      cardTheme: CardThemeData(
        color: cardBg,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF262E3B)),
        ),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: surfaceBg,
        elevation: 0,
        centerTitle: false,
      ),
    );
  }
}