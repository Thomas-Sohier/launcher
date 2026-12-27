// Layer 5 — visual identity (§5.4).
//
// Neutral graphite palette modelled on the console "Basic Black" theme,
// configurable accent (cyan default) for focus/selection, flat surfaces and a
// single pulsing focus frame shared by every screen.
//
// Organisation (see docs/ui-architecture.md, « Thème »):
//   - [LauncherTheme] (this file): the unscaled identity — Material
//     [ThemeData], [LauncherColors] and the text scale of the 1080p reference.
//   - [LauncherStyle] (launcher_style.dart): that identity resolved at one
//     responsive unit — named text roles, surfaces, spacing, radii and the
//     per-screen metrics. Widgets read it with `context.style`; the
//     multiplication by the unit happens there, once, never in a widget.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class LauncherTheme {
  LauncherTheme({required this.accent})
    : colors = LauncherColors(accent: accent),
      // Mise en cache immédiate : ColorScheme.fromSeed n'est exécuté qu'UNE
      // seule fois.
      material = _materialFor(LauncherColors(accent: accent));

  final Color accent;

  /// The palette, also registered in [material] as a [ThemeExtension].
  final LauncherColors colors;

  /// Instance unique et immuable de ThemeData.
  final ThemeData material;

  /// Bundled with the application (pubspec `fonts:`), never left to
  /// fontconfig: the kiosk renders what the captures show.
  static const fontFamily = 'Plus Jakarta Sans';

  /// Figures, paths, identifiers and controller glyphs.
  static const monoFamily = 'JetBrains Mono';

  /// This theme resolved at [unit] (1 = the 1080p reference).
  LauncherStyle at(double unit) => LauncherStyle(this, unit);

  static ThemeData _materialFor(LauncherColors colors) => ThemeData(
    useMaterial3: true,
    // No ink ripple: the press feedback is the focus frame's, and it obeys
    // the motion setting.
    splashFactory: NoSplash.splashFactory,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: colors.background,
    colorScheme: ColorScheme.fromSeed(
      seedColor: colors.accent,
      brightness: Brightness.dark,
      surface: colors.background,
    ),
    fontFamily: fontFamily,
    textTheme: const TextTheme(
      // Reference scale at 1080p: the mock-ups' 20, 18, 13, 12 and 11 px (at
      // 720p) times [mockupPixel]. LauncherText scales the resulting styles
      // with the unit and names them by role.
      displaySmall: TextStyle(fontSize: 30, fontWeight: FontWeight.w600),
      headlineSmall: TextStyle(fontSize: 27, fontWeight: FontWeight.w600),
      titleLarge: TextStyle(fontSize: 19.5, fontWeight: FontWeight.w500),
      titleMedium: TextStyle(fontSize: 19.5, fontWeight: FontWeight.w500),
      bodyLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
      bodyMedium: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500),
    ),
    extensions: [colors],
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LauncherTheme &&
          runtimeType == other.runtimeType &&
          accent == other.accent;

  @override
  int get hashCode => accent.hashCode;
}
