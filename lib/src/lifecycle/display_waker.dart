// Réveil de l'écran sur activité manette (§8, Annexe A), au plus une fois par
// intervalle.

import 'package:switch_launcher/src/lifecycle/ports/compositor_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class DisplayWaker {
  DisplayWaker(
    this._compositor, {
    this.minInterval = const Duration(seconds: 5),
    DateTime Function() clock = DateTime.now,
  }) : _clock = clock;

  final CompositorPort _compositor;
  final Duration minInterval;
  final DateTime Function() _clock;

  DateTime _lastWake = DateTime.fromMillisecondsSinceEpoch(0);

  /// Un échec est ignoré : la prochaine activité réessaie.
  Future<void> wake() async {
    final now = _clock();
    if (now.difference(_lastWake) < minInterval) return;
    _lastWake = now;
    try {
      await _compositor.wakeDisplay();
    } catch (error) {
      Log.lifecycle.fine('display not woken', error);
    }
  }
}
