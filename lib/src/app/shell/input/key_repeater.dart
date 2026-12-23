// Auto-repeat of a held D-pad / stick direction, for the launcher only.
//
// The gamepad backends report edges (pressed / released), not repeats; the
// keyboard already repeats through the OS. Holding a direction would otherwise
// force the user to hammer the button to cross a long row. The shell feeds
// every [NavEvent] here: the first press navigates at once (the shell does
// that), then after [initialDelay] the key repeats, accelerating smoothly from
// [interval] down to [fastInterval] over [accelerateAfter] ticks until it is
// released.
//
// Only the four directions repeat, unless [repeats] says otherwise (the virtual
// keyboard adds delete and the caret). Repetition stops on release, when another
// key is pressed, and as soon as the surface that took the first press is
// gone — see [surface].

import 'dart:async';

import 'package:launcher_input/launcher_input.dart';

class KeyRepeater {
  KeyRepeater({
    required this.onRepeat,
    required this.surface,
    this.initialDelay = const Duration(milliseconds: 380),
    this.interval = const Duration(milliseconds: 110),
    this.fastInterval = const Duration(milliseconds: 65),
    this.accelerateAfter = 8,
    bool Function(NavKey key)? repeats,
  }) : repeats = repeats ?? repeatable.contains;

  /// Replays [key] on the surface that owns it.
  final void Function(NavKey key) onRepeat;

  /// Identity of the surface that currently receives navigation (shell mode,
  /// modal, overlay...), or null when the launcher must not react at all (an
  /// application is in the foreground, a transition is running). A change
  /// between the press and a tick stops the repetition.
  final Object? Function() surface;

  /// Which keys repeat on the surface that owns them now.
  final bool Function(NavKey key) repeats;

  final Duration initialDelay;
  final Duration interval;
  final Duration fastInterval;
  final int accelerateAfter;

  static const repeatable = {NavKey.up, NavKey.down, NavKey.left, NavKey.right};

  NavKey? _held;
  Object? _origin;
  Timer? _timer;
  int _ticks = 0;

  /// The key being repeated, if any.
  NavKey? get held => _held;

  /// Feeds an input edge. Call after the shell handled a press.
  void handle(NavEvent event) {
    if (event.isDown) {
      cancel();
      if (!repeats(event.key)) return;
      final origin = surface();
      if (origin == null) return;
      _held = event.key;
      _origin = origin;
      _timer = Timer(initialDelay, _tick);
    } else if (event.key == _held) {
      cancel();
    }
  }

  Duration _nextInterval() {
    if (accelerateAfter <= 0 || fastInterval >= interval) return interval;
    final progress = ((_ticks - 1) / accelerateAfter).clamp(0.0, 1.0);
    final startUs = interval.inMicroseconds;
    final endUs = fastInterval.inMicroseconds;
    return Duration(
      microseconds: (startUs + (endUs - startUs) * progress).round(),
    );
  }

  void _tick() {
    final key = _held;
    if (key == null) return;
    if (surface() != _origin) {
      cancel();
      return;
    }
    _timer = null;
    _ticks++;
    onRepeat(key);
    if (_held == key && _timer == null) {
      _timer = Timer(_nextInterval(), _tick);
    }
  }

  void cancel() {
    _timer?.cancel();
    _timer = null;
    _held = null;
    _origin = null;
    _ticks = 0;
  }
}
