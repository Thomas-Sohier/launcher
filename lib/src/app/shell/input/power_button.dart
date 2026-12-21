// The machine's power button, as on a console: a short press puts it to
// sleep, a long one opens the Power menu.
//
// logind ignores the key in the game session (`HandlePowerKey=ignore`, set by
// the Bazzite image for Steam), so the launcher reads it passively and decides.
// After a sleep request the button is ignored for [holdoff], measured on the
// monotonic clock: it does not advance while the machine sleeps, so the press
// that wakes the console (delivered on resume) does not put it back to sleep.

import 'dart:async';

import 'package:launcher_input/launcher_input.dart';

class PowerButton {
  PowerButton({
    required this.onShortPress,
    required this.onLongPress,
    Duration Function()? monotonic,
    this.longPress = const Duration(milliseconds: 800),
    this.holdoff = const Duration(seconds: 5),
  }) : _monotonic = monotonic ?? _stopwatch;

  /// Sleep.
  final void Function() onShortPress;

  /// Power menu.
  final void Function() onLongPress;

  final Duration longPress;
  final Duration holdoff;
  final Duration Function() _monotonic;

  static final Stopwatch _clock = Stopwatch()..start();
  static Duration _stopwatch() => _clock.elapsed;

  Timer? _timer;
  bool _pressed = false;
  Duration? _sleptAt;

  /// Feeds a [NavKey.power] edge.
  void handle(NavEvent event) {
    if (event.key != NavKey.power) return;
    if (event.isDown) {
      if (_pressed || _inHoldoff) return;
      _pressed = true;
      _timer = Timer(longPress, () {
        _pressed = false;
        onLongPress();
      });
    } else if (_pressed) {
      _pressed = false;
      _timer?.cancel();
      _sleptAt = _monotonic();
      onShortPress();
    }
  }

  bool get _inHoldoff {
    final at = _sleptAt;
    return at != null && _monotonic() - at < holdoff;
  }

  void dispose() => _timer?.cancel();
}
