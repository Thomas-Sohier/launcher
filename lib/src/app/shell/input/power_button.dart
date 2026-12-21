// The machine's power button, as on a console: a press puts it to sleep.
//
// logind ignores the key in the game session (`HandlePowerKey=ignore`, set by
// the Bazzite image for Steam), so the launcher reads it passively and decides.
// The Legion Go button is an ACPI one (`PNP0C0C`): press and release arrive
// together when the button goes down, so a long press cannot be told apart
// and the press edge is the only signal used.
//
// After a sleep request the button is ignored for [holdoff], measured on the
// monotonic clock: it does not advance while the machine sleeps, so the press
// that wakes the console (delivered on resume) does not put it back to sleep.

import 'package:launcher_input/launcher_input.dart';

class PowerButton {
  PowerButton({
    required this.onPress,
    Duration Function()? monotonic,
    this.holdoff = const Duration(seconds: 5),
  }) : _monotonic = monotonic ?? _stopwatch;

  /// Sleep.
  final void Function() onPress;

  final Duration holdoff;
  final Duration Function() _monotonic;

  static final Stopwatch _clock = Stopwatch()..start();
  static Duration _stopwatch() => _clock.elapsed;

  Duration? _sleptAt;

  /// Feeds a [NavKey.power] edge.
  void handle(NavEvent event) {
    if (event.key != NavKey.power || !event.isDown) return;
    final at = _sleptAt;
    if (at != null && _monotonic() - at < holdoff) return;
    _sleptAt = _monotonic();
    onPress();
  }
}
