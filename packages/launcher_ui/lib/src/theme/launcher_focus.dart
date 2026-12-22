// The pulsing selection frame, expressed at the screen's unit.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class LauncherFocusStyle {
  const LauncherFocusStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  // Geometry.
  double get gap => 4 * unit;
  double get thickness => 5 * unit;
  double get popOutset => 7 * unit;

  /// Concentric glow strokes drawn around the main outline instead of a
  /// blurred stroke, which stays off Impeller's fast path. Each pass gives its
  /// stroke width and opacity weight relative to [glow].
  List<({double width, double weight})> get glowPasses => [
    (width: thickness + 12 * unit, weight: .16),
    (width: thickness + 7 * unit, weight: .28),
    (width: thickness + 3 * unit, weight: .45),
  ];
  double get coreWidth => (thickness * .28).clamp(1.0, 3.0);

  // Focus feedback: how much a focused element lifts, how far it goes down
  // when activated and how far it nudges against an edge.
  double get tileLift => 1.04;
  double get dockLift => 1.08;
  double get pressInset => 6 * unit;
  double get nudge => 9 * unit;

  // Motion.
  final Duration pulse = const Duration(milliseconds: 900);

  /// Half-breaths (accent → glow or back) before the pulse rests on the
  /// accent. Even, so it ends where it started. Bounded: an endless pulse
  /// keeps the engine drawing every frame at idle (~57 % of a core).
  final int pulsePasses = 6;
  final Duration pop = const Duration(milliseconds: 160);

  // Colour at pulse position [t] (0 accent … 1 glow) and entry opacity
  // [opacity] (0 … 1).
  Color pulseColor(double t) =>
      Color.lerp(colors.accent, colors.accentGlow, t)!;

  Color glow(double t, double opacity) =>
      pulseColor(t).withValues(alpha: .45 * (.55 + .45 * t) * opacity);

  Color glowPass(double t, double opacity, double weight) =>
      glow(t, opacity * weight);

  Color line(double t, double opacity) =>
      pulseColor(t).withValues(alpha: opacity);

  /// A thin bright core gives the frame its lit, two-tone look.
  Color core(double t, double opacity) =>
      colors.onSurface.withValues(alpha: .55 * (.4 + .6 * t) * opacity);

  @override
  bool operator ==(Object other) =>
      other is LauncherFocusStyle &&
      other.unit == unit &&
      other.colors == colors;

  @override
  int get hashCode => Object.hash(unit, colors);
}
