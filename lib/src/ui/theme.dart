// Layer 5 — visual identity (§5.4).
//
// Pure black background (OLED-friendly, Switch-dark feel), configurable accent
// (cyan default) for focus/selection, generous spacing, minimal chrome.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

// --- Riverpod Provider -------------------------------------------------------

/// Provider mis en cache : ne recrée le thème QUE si l'accent de couleur change dans les réglages.
final launcherThemeProvider = Provider<LauncherTheme>((ref) {
  final accent = ref.watch(settingsProvider.select((s) => s.accent));
  return LauncherTheme(accent: accent);
});

// --- Domain Model -----------------------------------------------------------

@immutable
class LauncherTheme {
  LauncherTheme({required this.accent})
      // 🎯 Mise en cache immédiate : ColorScheme.fromSeed n'est exécuté qu'UNE seule fois
      : material = ThemeData(
          useMaterial3: true,
          brightness: Brightness.dark,
          scaffoldBackgroundColor: const Color(0xFF17191F),
          colorScheme: ColorScheme.fromSeed(
            seedColor: accent,
            brightness: Brightness.dark,
            surface: const Color(0xFF17191F),
          ),
          fontFamily: 'Roboto',
        );

  final Color accent;

  // Couleurs statiques constantes (0 coût mémoire)
  final Color background = const Color(0xFF17191F);
  final Color backgroundTop = const Color(0xFF20242C);
  final Color backgroundBottom = const Color(0xFF101216);
  final Color onSurface = const Color(0xFFF2F2F2);
  final Color muted = const Color(0xFF9AA0A6);
  final Color tilePlaceholder = const Color(0xFF262B33);
  final Color selectionRing = const Color(0xFFFFFFFF);
  final Color overlayScrim = const Color(0xD9101216);

  /// Instance unique et immuable de ThemeData
  final ThemeData material;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is LauncherTheme && runtimeType == other.runtimeType && accent == other.accent;

  @override
  int get hashCode => accent.hashCode;
}
