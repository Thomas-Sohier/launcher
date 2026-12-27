// The palette stays readable: every text role on every surface it is drawn on,
// and the surfaces told apart from the page behind them.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';

double _contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return (math.max(la, lb) + .05) / (math.min(la, lb) + .05);
}

void main() {
  const colors = LauncherColors(accent: Color(0xFF38BDF8));
  final surfaces = {
    'background': colors.background,
    'surface': colors.surface,
    'chrome': colors.chrome,
    'card on background': Color.alphaBlend(colors.cardIdle, colors.background),
    'card on surface': Color.alphaBlend(colors.cardIdle, colors.surface),
  };

  test('texts keep a contrast of 4.5 on every surface', () {
    final texts = {
      'onSurface': colors.onSurface,
      'textSecondary': colors.textSecondary,
      'muted': colors.muted,
      'textSubtle': colors.textSubtle,
      'rowDescription': colors.rowDescription,
      'sidebarText': colors.sidebarText,
      'segmentInactiveText': colors.segmentInactiveText,
      'accent': colors.accent,
      'dangerSoft': colors.dangerSoft,
      'dangerText': colors.dangerText,
      'warning': colors.warning,
    };
    for (final MapEntry(key: surface, value: under) in surfaces.entries) {
      for (final MapEntry(key: text, value: color) in texts.entries) {
        expect(
          _contrast(color, under),
          greaterThanOrEqualTo(4.5),
          reason: '$text on $surface',
        );
      }
    }
  });

  test('the dock buttons stand out from the page, and their glyph on them', () {
    expect(
      _contrast(colors.dockButton, colors.background),
      greaterThanOrEqualTo(1.8),
    );
    expect(
      _contrast(colors.textSecondary, colors.dockButton),
      greaterThanOrEqualTo(4.5),
    );
  });

  test('nothing darker than the page is used for a surface', () {
    final page = colors.background.computeLuminance();
    for (final surface in [colors.surface, colors.chrome, colors.toastFill]) {
      expect(surface.computeLuminance(), greaterThan(page));
    }
  });
}
