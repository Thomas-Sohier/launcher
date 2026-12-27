// Gives a game its render resolution when it starts, and the screen's back when
// it ends. Best effort: a game never fails to start for it.

import 'package:switch_launcher/src/features/game_resolution/game_resolution_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class GameResolutionSession {
  GameResolutionSession(this._port, {required this.screen});

  final GameResolutionPort _port;

  /// Size of the screen now; null when unknown.
  final PixelSize? Function() screen;

  /// Size asked for, null for the screen's: nothing is written on a console
  /// where nobody asked for anything.
  PixelSize? _asked;

  /// Whether [_asked] still has to be written again, see [gameStarted].
  bool _toRepeat = false;
  Future<void> _queue = Future.value();

  /// [percent] is null for what does not start through Steam.
  Future<void> begin(int? percent) => _then(() async {
    final size = screen();
    if (percent == null || percent >= 100 || size == null) return _giveBack();
    final target = renderSize(size, percent);
    await _port.setSize(target);
    _asked = target;
    _toRepeat = true;
    Log.perf.info('render resolution: ${target.width}x${target.height}');
  });

  /// The process of the game exists, its window does not yet. The Steam client
  /// writes the size of its own settings just before it creates the process:
  /// ours is written again, once.
  Future<void> gameStarted() => _then(() async {
    final asked = _asked;
    if (asked == null || !_toRepeat) return;
    _toRepeat = false;
    await _port.setSize(asked);
    Log.perf.info('render resolution: written again after Steam');
  });

  Future<void> end() => _then(_giveBack);

  Future<void> _giveBack() async {
    if (_asked == null) return;
    await _port.setSize(null);
    _asked = null;
    Log.perf.info('render resolution: that of the screen');
  }

  Future<void> _then(Future<void> Function() job) =>
      _queue = _queue.then((_) async {
        if (!_port.isSupported) return;
        try {
          await job();
        } on GameResolutionException catch (e) {
          Log.perf.warning('render resolution not changed', e);
        }
      });
}
