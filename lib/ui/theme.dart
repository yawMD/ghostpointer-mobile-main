import 'package:flutter/material.dart';

/// Black and white only, like the desktop app: no accent colours.
ThemeData _theme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final ink = isDark ? Colors.white : Colors.black;
  final paper = isDark ? Colors.black : Colors.white;
  final scheme = ColorScheme(
    brightness: brightness,
    primary: ink,
    onPrimary: paper,
    secondary: ink,
    onSecondary: paper,
    error: ink,
    onError: paper,
    surface: paper,
    onSurface: ink,
    surfaceContainerHighest: isDark ? const Color(0xFF1C1C1C) : const Color(0xFFF2F2F2),
    outline: isDark ? const Color(0xFF555555) : const Color(0xFFBBBBBB),
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: paper,
    appBarTheme: AppBarTheme(backgroundColor: paper, foregroundColor: ink, elevation: 0, scrolledUnderElevation: 0),
    filledButtonTheme: FilledButtonThemeData(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)))),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), foregroundColor: ink, side: BorderSide(color: scheme.outline), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
    ),
    inputDecorationTheme: InputDecorationTheme(border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)), focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: ink, width: 2))),
    cardTheme: CardThemeData(color: scheme.surfaceContainerHighest, elevation: 0, margin: EdgeInsets.zero, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
  );
}

ThemeData lightTheme() => _theme(Brightness.light);
ThemeData darkTheme() => _theme(Brightness.dark);

const pagePadding = EdgeInsets.symmetric(horizontal: 20, vertical: 16);
