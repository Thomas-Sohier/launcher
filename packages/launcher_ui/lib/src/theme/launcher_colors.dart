// The launcher's palette, by role.
//
// Neutral graphite modelled on the console "Basic Black" theme, plus one
// configurable accent (cyan by default) for focus and selection. Registered as
// a [ThemeExtension] of the Material theme so `Theme.of(context)` and
// `context.style.colors` read the same instance.
//
// Opacities of a colour are derived here (getters below), never in a widget:
// widgets read an opaque or already-translucent role and apply nothing.

import 'package:material_ui/material_ui.dart';

@immutable
class LauncherColors extends ThemeExtension<LauncherColors> {
  const LauncherColors({required this.accent});

  /// Selection and focus colour, chosen in Settings › Appearance.
  final Color accent;

  // --- Surfaces -------------------------------------------------------------

  /// Page background of every screen.
  final Color background = const Color(0xFF2D2D2D);

  /// Panels and dialogs: graphite, one step above [background].
  final Color surface = const Color(0xFF3A3A3A);

  /// Tiles and cards sitting on a page (settings learning card, controllers).
  final Color tile = const Color(0xFF353535);
  final Color tileBorder = const Color(0xFF474747);

  /// Artwork placeholder on the home tiles.
  final Color tilePlaceholder = const Color(0xFF424242);

  /// Fill of a focused row (translucent white over any surface).
  final Color focusedFill = const Color(0x14FFFFFF);

  /// Keys of the virtual keyboard: the characters, and the darker keys that
  /// act on the text.
  final Color keyFill = const Color(0xFF4C4C4C);
  final Color keyFillSpecial = const Color(0xFF303030);

  // --- Content --------------------------------------------------------------

  final Color onSurface = const Color(0xFFFFFFFF);
  final Color muted = const Color(0xFFA5A5A5);

  /// Content drawn on an [accent] fill (toggle knob, pressed key).
  final Color onAccent = const Color(0xFF1E1E1E);

  // --- Lines ----------------------------------------------------------------

  final Color divider = const Color(0xFF545454);
  final Color dividerSoft = const Color(0xFF444444);

  // --- Status ---------------------------------------------------------------

  /// Destructive actions and alerts (power off, quit, low battery).
  final Color danger = const Color(0xFFFF6B6B);

  /// Lighter [danger] for text and glyphs on a dark surface.
  final Color dangerSoft = const Color(0xFFFF8A96);
  final Color success = const Color(0xFF35D598);
  final Color successSoft = const Color(0xFF8FF0C3);

  // --- Scrims and shadows ---------------------------------------------------

  /// Veil behind a modal panel.
  final Color scrim = const Color(0xB8000000);

  /// Veil behind the "press a button" learning card.
  final Color scrimLearning = const Color(0xC8000000);

  /// Drop shadow under panels and pills.
  final Color shadow = const Color(0xFF000000);

  // --- Controls -------------------------------------------------------------

  final Color controlOffBorder = const Color(0xFF6A6A6A);
  final Color controlOffKnob = const Color(0xFFA8A8A8);
  final Color swatchBorder = const Color(0x40FFFFFF);

  /// Toast pill: graphite at 95 % opacity.
  final Color toastFill = const Color(0xF23A3A3A);

  // --- QR code ----------------------------------------------------------------

  /// Dark on light whatever the theme: readers expect it.
  final Color codeInk = const Color(0xFF000000);
  final Color codePaper = const Color(0xFFFFFFFF);

  // --- Dock -----------------------------------------------------------------

  final Color dockFill = const Color(0xFF4A4A4A);
  final Color dockIcon = const Color(0xFFEDEDED);

  // --- Overlays on artwork --------------------------------------------------

  /// Text and glyphs drawn over cover art.
  final Color onArtwork = const Color(0xFFFFFFFF);

  /// Content of a disabled row (menu entry the system cannot drive).
  Color get onSurfaceDisabled => onSurface.withValues(alpha: .35);

  // --- Derived --------------------------------------------------------------

  /// Second colour of the focus pulse, a brighter turquoise of the accent.
  Color get accentGlow =>
      Color.lerp(accent, const Color(0xFFB4FFF6), .55) ?? accent;

  @override
  LauncherColors copyWith({Color? accent}) =>
      LauncherColors(accent: accent ?? this.accent);

  /// The palette is fixed apart from the accent, which is never animated:
  /// switching is immediate.
  @override
  LauncherColors lerp(LauncherColors? other, double t) =>
      other == null || t < .5 ? this : other;

  @override
  bool operator ==(Object other) =>
      other is LauncherColors && other.accent == accent;

  @override
  int get hashCode => accent.hashCode;
}
