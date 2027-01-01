import 'package:flutter/material.dart';

import '../features/settings/presentation/personalization.dart';

ThemeData spendwiseTheme(
  Brightness brightness, [
  DisplayPreferences display = const DisplayPreferences(),
]) {
  final dark = brightness == Brightness.dark;
  final primary = Color(dark ? display.accent.dark : display.accent.light);
  final ink = Color(dark ? 0xfff8fafc : 0xff0f172a);
  final scheme =
      ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
        primary: primary,
        onPrimary: Color(dark ? 0xff17194a : 0xffffffff),
        surface: Color(dark ? 0xff181b23 : 0xffffffff),
        onSurface: ink,
        onSurfaceVariant: Color(dark ? 0xff94a3b8 : 0xff475569),
        outlineVariant: Color(dark ? 0xff2c303e : 0xffe5e9f2),
      );
  final theme = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: dark && display.has(DisplayOption.black)
        ? Colors.black
        : Color(dark ? 0xff0f1117 : 0xfff8fafc),
  );
  return theme.copyWith(
    textTheme: theme.textTheme.copyWith(
      headlineLarge: TextStyle(
        fontWeight: FontWeight.w700,
        fontSize: 32,
        letterSpacing: -1,
        color: ink,
      ),
      titleMedium: TextStyle(
        fontWeight: FontWeight.w600,
        fontSize: 17,
        color: ink,
      ),
      bodyMedium: TextStyle(
        fontSize: 15,
        height: 1.5,
        color: scheme.onSurfaceVariant,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      elevation: 0,
      indicatorColor: scheme.primaryContainer,
      height: 76,
    ),
  );
}
