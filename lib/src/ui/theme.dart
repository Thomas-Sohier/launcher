// Layer 5 — visual identity (§5.4).
//
// Pure black background (OLED-friendly, Switch-dark feel), configurable accent
// (cyan default) for focus/selection, generous spacing, minimal chrome.

import 'package:flutter/material.dart';

import '../config/config_model.dart';

class LauncherTheme {
  LauncherTheme(this.settings);

  final Settings settings;

  // Dark grey rather than pure black (softer, "breathes" more).
  Color get background => const Color(0xFF17191F);
  Color get backgroundTop => const Color(0xFF20242C); // subtle top gradient
  Color get backgroundBottom => const Color(0xFF101216);
  Color get accent => settings.accent;
  Color get onSurface => const Color(0xFFF2F2F2);
  Color get muted => const Color(0xFF9AA0A6);
  Color get tilePlaceholder => const Color(0xFF262B33);
  Color get selectionRing => const Color(0xFFFFFFFF); // white breathing ring
  Color get overlayScrim => const Color(0xD9101216);

  ThemeData get material => ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: background,
        colorScheme: ColorScheme.fromSeed(
          seedColor: accent,
          brightness: Brightness.dark,
          surface: background,
        ),
        fontFamily: 'Roboto',
      );
}
