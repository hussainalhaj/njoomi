import 'package:flutter/material.dart';

class Brand {
  Brand._();
  static const emerald = Color(0xFF126B59);
  static const emeraldDark = Color(0xFF0B4A3D);
  static const gold = Color(0xFFFFD36A);
  static const goldDeep = Color(0xFFB8860B);
  static const cream = Color(0xFFF8F9F5);
  static const ink = Color(0xFF1F2937);
  static const success = Color(0xFF1E8E5A);
  static const warning = Color(0xFFB45309);
  static const danger = Color(0xFFB42318);

  static const childColors = [
    '#126B59', '#2563EB', '#9333EA', '#DB2777', '#EA580C', '#0891B2', '#65A30D', '#CA8A04',
  ];

  static Color parse(String? hex, [Color fallback = emerald]) {
    if (hex == null || hex.length != 7) return fallback;
    return Color(int.parse('FF${hex.substring(1)}', radix: 16));
  }
}

ThemeData buildTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: Brand.emerald,
    brightness: brightness,
    primary: dark ? const Color(0xFF5FD0B4) : Brand.emerald,
    secondary: Brand.gold,
    surface: dark ? const Color(0xFF111917) : Colors.white,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    brightness: brightness,
    fontFamily: 'Tajawal',
    scaffoldBackgroundColor: dark ? const Color(0xFF0B1210) : Brand.cream,
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: dark ? const Color(0xFFE7ECEA) : Brand.ink,
      displayColor: dark ? const Color(0xFFE7ECEA) : Brand.ink,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      foregroundColor: dark ? Colors.white : Brand.ink,
      titleTextStyle: TextStyle(
          fontFamily: 'Tajawal', fontSize: 20, fontWeight: FontWeight.w700, color: dark ? Colors.white : Brand.ink),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: dark ? Colors.white10 : const Color(0xFFE6E9E3)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontFamily: 'Tajawal', fontSize: 17, fontWeight: FontWeight.w700),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 52),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontFamily: 'Tajawal', fontSize: 16, fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: dark ? const Color(0xFF18221F) : Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: dark ? Colors.white24 : const Color(0xFFD9DED6)),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      indicatorColor: Brand.gold.withValues(alpha: 0.55),
      labelTextStyle: WidgetStateProperty.all(const TextStyle(fontFamily: 'Tajawal', fontSize: 12, fontWeight: FontWeight.w600)),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}
