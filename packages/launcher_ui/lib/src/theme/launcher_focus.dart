// The controller focus frame, strictly distinct from active accent states.
//
// Focus is always a crisp pure white 2 px outline (`colors.focusOutline`) with
// a subtle white halo (`colors.focusHalo`). Active states (toggles, selected
// segments, active tiles) use `accent` / `accentSoft` / `accentBorder` instead.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class LauncherFocusStyle {
  const LauncherFocusStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  // Geometry.
  double get gap => 2 * unit;
  double get thickness => (2 * unit).clamp(1.5, 3.5);
  double get haloWidth => thickness + 6 * unit;
  double get popOutset => 4 * unit;

  /// Concentric accent halo drawn around the crisp white focus outline instead
  /// of a blurred stroke, which stays off Impeller's fast path.
  List<({double width, double weight})> get glowPasses => [
    (width: thickness + 6 * unit, weight: 1.0),
  ];
  double get coreWidth => 0;

  // Focus feedback: how much a focused element lifts, how far it goes down
  // when activated and how far it nudges against an edge.
  double get tileLift => 1.04;
  double get dockLift => 1.08;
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
      colors.focusHalo.withValues(alpha: colors.focusHalo.a * opacity);

  Color glowPass(double t, double opacity, double weight) =>
      colors.focusHalo.withValues(alpha: colors.focusHalo.a * opacity * weight);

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
