// The controller focus frame, strictly distinct from active accent states.
//
// Focus is always a crisp 2 px outline (`colors.focusOutline`) in a soft ring of
// the accent (`colors.accentHalo`), in pixels of the 720p mock-ups. Active states (toggles, selected
// segments, active tiles) use `accent` / `accentSoft` / `accentBorder` instead.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class LauncherFocusStyle {
  const LauncherFocusStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  double get _px => mockupPixel * unit;

  // Geometry.
  double get thickness => (2 * _px).clamp(2.0, 6.0);

  /// Accent ring around the outline, from the element's edge.
  double get ring => 3 * _px;
  double get popOutset => 4 * unit;
  double get coreWidth => 0;

  // Focus feedback: how far a focused tile rises, how far it goes down
  // when activated and how far it nudges against an edge.
  double get tileRaise => 4 * _px;
  double get pressInset => 6 * unit;
  double get nudge => 9 * unit;

  // Motion.
  final Duration pulse = const Duration(milliseconds: 900);

  /// No endless pulsing focus outline: focus is static and crisp so it is
  /// never confused with an active accent control.
  final int pulsePasses = 0;
  final Duration pop = const Duration(milliseconds: 140);

  // Colour at pulse position [t] (kept for compatibility; focus stays white).
  Color pulseColor(double t) => colors.focusOutline;

  Color glow(double t, double opacity) =>
      colors.accentHalo.withValues(alpha: colors.accentHalo.a * opacity);

  Color line(double t, double opacity) =>
      colors.focusOutline.withValues(alpha: opacity);

  Color core(double t, double opacity) => Colors.transparent;

  @override
  bool operator ==(Object other) =>
      other is LauncherFocusStyle &&
      other.unit == unit &&
      other.colors == colors;

  @override
  int get hashCode => Object.hash(unit, colors);
}
