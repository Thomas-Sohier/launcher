// Motion, by role: the durations and curves of the interface's animations.
//
// `MediaQuery.disableAnimations` is the one switch for "animations off":
// every duration is then zero, so a widget animating through `context.motion`
// needs no condition of its own.

import 'package:flutter/widgets.dart';

@immutable
class LauncherMotion {
  const LauncherMotion({this.enabled = true});

  final bool enabled;

  Duration _of(int milliseconds) =>
      enabled ? Duration(milliseconds: milliseconds) : Duration.zero;

  /// Feedback on the element itself: a press, a selection.
  Duration get fast => _of(120);

  /// A value or a small element moving: a switch, a row unfolding.
  Duration get medium => _of(200);

  /// A panel or an overlay coming in.
  Duration get slow => _of(360);

  /// From one page to another.
  Duration get page => _of(280);

  /// Default easing: quick to leave, settles gently.
  Curve get standard => Curves.easeOutCubic;

  /// Draws the eye: overshoots slightly before settling.
  Curve get emphasised => Curves.easeOutBack;

  @override
  bool operator ==(Object other) =>
      other is LauncherMotion && other.enabled == enabled;

  @override
  int get hashCode => enabled.hashCode;
}

extension LauncherMotionContext on BuildContext {
  /// The motion in force, following the accessibility flag of [MediaQuery].
  LauncherMotion get motion => LauncherMotion(
    enabled: !(MediaQuery.maybeDisableAnimationsOf(this) ?? false),
  );
}
