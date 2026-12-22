// The press and bump signals: the application says "A was pressed" or "the
// cursor hit an edge", the focused [FocusFrame] answers with a brief motion.
//
// Active frames attach themselves in the order they receive the focus; a
// signal only reaches the last one, so a modal's row answers, not the tile
// behind its scrim.

import 'package:flutter/widgets.dart';
import 'package:launcher_input/launcher_input.dart';

enum FocusImpulse { press, bump }

typedef FocusFeedbackTarget = void Function(FocusImpulse impulse, NavKey? key);

class FocusFeedback {
  final _targets = <FocusFeedbackTarget>[];

  /// The navigation key being handled: it gives a bump its direction, and a
  /// value or a page the side it comes from.
  NavKey? lastKey;

  void attach(FocusFeedbackTarget target) {
    _targets
      ..remove(target)
      ..add(target);
  }

  void detach(FocusFeedbackTarget target) => _targets.remove(target);

  /// The focused element was activated.
  void press() => _send(FocusImpulse.press);

  /// The cursor could not move further.
  void bump() => _send(FocusImpulse.bump);

  void _send(FocusImpulse impulse) {
    if (_targets.isNotEmpty) _targets.last(impulse, lastKey);
  }
}

/// Holds the pulse of the frames below on the accent: above a game, every frame
/// drawn is taken from it. The short motions (pop, press, bump) stay.
class FocusPulseOff extends InheritedWidget {
  const FocusPulseOff({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FocusPulseOff>() != null;

  @override
  bool updateShouldNotify(FocusPulseOff oldWidget) => false;
}

/// Keeps the frames below from answering (a modal on its way out).
class FocusFeedbackMute extends InheritedWidget {
  const FocusFeedbackMute({
    super.key,
    required this.muted,
    required super.child,
  });

  final bool muted;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<FocusFeedbackMute>()?.muted ??
      false;

  @override
  bool updateShouldNotify(FocusFeedbackMute oldWidget) =>
      muted != oldWidget.muted;
}
