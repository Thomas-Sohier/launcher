// Motion, by role: the durations and curves of the interface's animations.
//
// `MediaQuery.disableAnimations` is the one switch for "animations off" (the
// app sets it from the `animations` setting, the system accessibility flag
// still wins): every duration is then zero, so a widget animating through
// `context.motion` needs no condition of its own.

import 'package:flutter/widgets.dart';

@immutable
class LauncherMotion {
  const LauncherMotion({this.enabled = true});

  final bool enabled;

  Duration _of(int milliseconds) =>
      enabled ? Duration(milliseconds: milliseconds) : Duration.zero;

  /// The focus and the selection moving: lift, row background, labels.
  Duration get fast => _of(120);

  /// Press-down and release of the activated element.
  Duration get press => _of(150);

  /// Something leaving: a closing modal, a toast going away.
  Duration get exit => _of(140);

  /// A value or a small element moving: a switch, a level, a scroll.
  Duration get medium => _of(180);

  /// The cursor bumping against an edge.
  Duration get bump => _of(220);

  /// A panel or an overlay coming in.
  Duration get slow => _of(220);

  /// From one page to another.
  Duration get page => _of(260);

  /// Cross-fade between two dynamic game hero backdrops on the home screen.
  Duration get backdropFade => _of(420);

  /// Slow, subtle Ken Burns drift of the active game hero backdrop.
  Duration get backdropDrift => _of(18000);

  /// Default easing: quick to leave, settles gently.
  Curve get standard => Curves.easeOutCubic;

  /// Smooth easing for continuous pulses and progress bars.
  Curve get smooth => Curves.easeInOut;

  /// Decelerating curve for short impulses and nudges.
  Curve get decelerate => Curves.easeOut;

  /// Draws the eye: overshoots slightly before settling.
  Curve get emphasised => Curves.easeOutBack;

  /// Starting opacity for a subtle in-place content swap (`ContentSwitcher`).
  double get switchFromSubtle => .2;

  /// Starting opacity for a controller hint label swap (`ContentSwitcher`).
  double get switchFromHint => .25;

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

/// Scrolling under the motion setting.
extension MotionScroll on ScrollController {
  /// Animates to [offset]; jumps there when animations are off (`animateTo`
  /// rejects a zero duration).
  void scrollTo(double offset, {required LauncherMotion motion}) {
    if (motion.enabled) {
      animateTo(offset, duration: motion.medium, curve: motion.standard);
    } else {
      jumpTo(offset);
    }
  }
}
