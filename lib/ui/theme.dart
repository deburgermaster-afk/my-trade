import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

class C {
  static const bg = Color(0xFF0B0E11);
  static const panel = Color(0xFF12161C);
  static const line = Color(0xFF232A33);
  static const text = Color(0xFFEAECEF);
  static const dim = Color(0xFF8A939E);
  static const up = Color(0xFF0ECB81);
  static const down = Color(0xFFF6465D);
  static const accent = Color(0xFFF0B90B);
  static const blue = Color(0xFF3D8BFD);
  static const purple = Color(0xFFB07CFF);
}

/// Minimum touch target — Drew lesson: everything thumb-sized.
const double kTap = 52;

const tnum = [FontFeature.tabularFigures()];

TextStyle mono(double size,
        {Color color = C.text, FontWeight w = FontWeight.w500}) =>
    TextStyle(
        fontSize: size, color: color, fontWeight: w, fontFeatures: tnum);

ThemeData buildTheme() {
  final base = ThemeData.dark(useMaterial3: true);
  return base.copyWith(
    scaffoldBackgroundColor: C.bg,
    colorScheme: base.colorScheme.copyWith(
      primary: C.accent,
      secondary: C.accent,
      surface: C.panel,
      error: C.down,
    ),
    dividerColor: C.line,
    textTheme: base.textTheme.apply(bodyColor: C.text, displayColor: C.text),
    materialTapTargetSize: MaterialTapTargetSize.padded,
    visualDensity: VisualDensity.standard,
    splashFactory: InkRipple.splashFactory,
    inputDecorationTheme: const InputDecorationTheme(
      isDense: false,
      contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 16),
      border: UnderlineInputBorder(borderSide: BorderSide(color: C.line)),
      enabledBorder: UnderlineInputBorder(borderSide: BorderSide(color: C.line)),
      labelStyle: TextStyle(color: C.dim),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? C.accent : C.dim),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: C.panel,
      contentTextStyle: TextStyle(color: C.text, fontSize: 15),
    ),
  );
}

Color biasColor(String b) => b == 'long'
    ? C.up
    : b == 'short'
        ? C.down
        : C.accent;

String fmtNum(double v, int d) {
  if (v.isNaN || v.isInfinite) return '—';
  return v.toStringAsFixed(d);
}

String fmtUsd(double v) =>
    '${v < 0 ? '−' : ''}\$${v.abs().toStringAsFixed(2)}';

String fmtVol(double v) {
  if (v >= 1e9) return '${(v / 1e9).toStringAsFixed(2)}B';
  if (v >= 1e6) return '${(v / 1e6).toStringAsFixed(1)}M';
  if (v >= 1e3) return '${(v / 1e3).toStringAsFixed(1)}K';
  return v.toStringAsFixed(0);
}
