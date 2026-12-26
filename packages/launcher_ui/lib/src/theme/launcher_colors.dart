// The launcher's palette, by role.
//
// Cool slate dark theme modelled on handheld console OS surfaces, plus one
// configurable accent (cyan by default) strictly reserved for active states
// and a subtle halo around the white controller focus ring. Registered as a
// [ThemeExtension] of the Material theme so `Theme.of(context)` and
// `context.style.colors` read the same instance.
//
// Opacities of a colour are derived here (getters below), never in a widget:
// widgets read an opaque or already-translucent role and apply nothing.

import 'package:material_ui/material_ui.dart';

@immutable
class LauncherColors extends ThemeExtension<LauncherColors> {
  const LauncherColors({required this.accent});

  /// Active state and focus-halo colour, chosen in Settings › Appearance.
  final Color accent;

  // --- Surfaces -------------------------------------------------------------

  /// Page background of every screen.
  final Color background = const Color(0xFF0B0E14);

  /// Drawers (`QuickMenu`, `OverlayMenu`), modals and right panels.
  final Color surface = const Color(0xFF12161F);

  /// Translucent drawer surface for Quick Menu & Guide (alpha 96 %).
  final Color bgDrawer = const Color(0xF511161F);

  /// Translucent right detail pane of Settings (alpha 65 %).
  final Color bgDetailPane = const Color(0xA612161F);

  /// Centered modal panels (Options, Power).
  final Color bgModal = const Color(0xFF141923);

  /// Top bar, L/R rail, sidebar and controller hints footer.
  final Color chrome = const Color(0xFF0D1118);

  /// Control surface at rest (4.5 % white).
  final Color tile = const Color(0x0CFFFFFF);
  final Color tileBorder = const Color(0x13FFFFFF);

  /// Console card surfaces (handoff tokens).
  final Color cardIdle = const Color(0x0BFFFFFF);
  final Color cardHover = const Color(0x14FFFFFF);
  final Color cardElevated = const Color(0x0FFFFFFF);
  final Color segmentedTrack = const Color(0x66080B10);

  /// Artwork placeholder on the home tiles.
  final Color tilePlaceholder = const Color(0xFF181D29);
  final Color coverFallbackTop = const Color(0xFF1B2331);
  final Color coverFallbackBottom = const Color(0xFF11161F);

  /// Fill of a hovered or focused row (8 % white over any surface).
  final Color focusedFill = const Color(0x14FFFFFF);

  /// Keys of the virtual keyboard: the characters, and the darker keys that
  /// act on the text.
  final Color keyFill = const Color(0xFF1E2430);
  final Color keyFillSpecial = const Color(0xFF11151E);

  // --- Content --------------------------------------------------------------

  final Color onSurface = const Color(0xFFF4F7FB);
  final Color rowLabel = const Color(0xFFEEF2F6);
  final Color textSecondary = const Color(0xFFCBD5E1);
  final Color muted = const Color(0xFF8D9EB2);
  final Color textSubtle = const Color(0xFF6E7F94);
  final Color segmentInactiveText = const Color(0xFF9EB0C4);

  /// Content drawn on an [accent] fill, with guaranteed contrast.
  Color get onAccent => accent.computeLuminance() > 0.35
      ? const Color(0xFF06131D)
      : const Color(0xFFF4F7FB);

  /// Alias of [onAccent] matching the design-system handoff token name.
  Color get accentOn => onAccent;

  /// Lighter hover variant of the current [accent].
  Color get accentHover =>
      Color.lerp(accent, const Color(0xFFFFFFFF), .38) ?? accent;

  // --- Lines ----------------------------------------------------------------

  /// Hairline separator (7.5 % white).
  final Color divider = const Color(0x13FFFFFF);
  final Color dividerSoft = const Color(0x0EFFFFFF);
  final Color borderSubtle = const Color(0x13FFFFFF);
  final Color borderHairline = const Color(0x1AFFFFFF);

  // --- Status ---------------------------------------------------------------

  /// Destructive actions and alerts (power off, quit, low battery).
  final Color danger = const Color(0xFFF87171);

  /// Lighter [danger] for text and glyphs on a dark surface.
  final Color dangerSoft = const Color(0xFFFF8A96);

  /// Translucent fill & border for active danger tiles/rows (airplane mode,
  /// destructive actions).
  final Color dangerFillSoft = const Color(0x1FF87171);
  final Color dangerBorder = const Color(0x4DF87171);
  final Color dangerText = const Color(0xFFFCA5A5);

  /// Low battery / caution state.
  final Color warning = const Color(0xFFFBBF24);

  /// Healthy daemon / battery OK state.
  final Color healthy = const Color(0xFF34D399);
  final Color success = const Color(0xFF35D49A);
  final Color successSoft = const Color(0xFF8FF0C3);

  // --- Scrims and shadows ---------------------------------------------------

  /// Veil behind a modal panel.
  final Color scrim = const Color(0xB8000000);

  /// Veil behind the "press a button" learning card.
  final Color scrimLearning = const Color(0xC8000000);

  /// Drop shadow under panels and pills.
  final Color shadow = const Color(0xFF000000);

  // --- Controls -------------------------------------------------------------

  final Color controlOffBorder = const Color(0x33FFFFFF);
  final Color controlOffKnob = const Color(0xFF8D9EB2);
  final Color sliderTrack = const Color(0x24FFFFFF);
  final Color toggleOffTrack = const Color(0x29FFFFFF);
  final Color toggleOffKnob = const Color(0xFFCBD5E1);
  final Color glyphFill = const Color(0x24FFFFFF);
  final Color glyphBorder = const Color(0x2EFFFFFF);
  final Color swatchBorder = const Color(0x40FFFFFF);

  /// Toast pill: elevated slate at 95 % opacity.
  final Color toastFill = const Color(0xF212161F);

  // --- QR code ----------------------------------------------------------------

  /// Dark on light whatever the theme: readers expect it.
  final Color codeInk = const Color(0xFF000000);
  final Color codePaper = const Color(0xFFFFFFFF);

  // --- Dock -----------------------------------------------------------------

  final Color dockFill = const Color(0xFF181D29);
  final Color dockIcon = const Color(0xFFF4F7FB);

  // --- Overlays on artwork --------------------------------------------------

  /// Text and glyphs drawn over cover art.
  final Color onArtwork = const Color(0xFFFFFFFF);

  /// Content of a disabled row (menu entry the system cannot drive).
  Color get onSurfaceDisabled => onSurface.withValues(alpha: .35);

  // --- Focus & active derived -----------------------------------------------

  /// Crisp pure white outline for controller focus (never confused with active).
  final Color focusOutline = const Color(0xFFFFFFFF);

  /// Soft white halo around the controller focus ring (white @ 18 %).
  final Color focusHalo = const Color(0x2EFFFFFF);

  /// Soft fill for active tiles, toggle buttons and active sidebar items.
  Color get accentSoft => accent.withValues(alpha: .14);

  /// 1 px border for active tiles and active sidebar items.
  Color get accentBorder => accent.withValues(alpha: .42);

  /// Subtle halo around the white controller focus ring (compatibility alias).
  Color get accentHalo => accent.withValues(alpha: .28);

  /// Second colour of the accent glow, kept for compatibility.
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
