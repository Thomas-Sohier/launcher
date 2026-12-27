// Size of the games' display under gamescope: `[server, width, height,
// allowSuperRes]` in GAMESCOPE_XWAYLAND_MODE_CONTROL, on the root window of the
// first Xwayland. Steam starts its games on the second one; the first shows the
// launcher and must keep its size.

import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/game_resolution/game_resolution_port.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

class GamescopeGameResolution implements GameResolutionPort {
  GamescopeGameResolution({required Future<X11Session> Function() openSession})
    : _open = openSession;

  static const modeAtom = 'GAMESCOPE_XWAYLAND_MODE_CONTROL';
  static const gameServer = 1;

  /// Without super resolution, gamescope brings a larger size back to the
  /// screen's: this stands for the screen, whichever it is.
  static const beyondScreen = 16384;
  static const smallest = 320;

  final Future<X11Session> Function() _open;
  Future<X11Session>? _session;

  @override
  bool get isSupported => true;

  @override
  Future<void> setSize(PixelSize? size) async {
    final (:width, :height) =
        size ?? (width: beyondScreen, height: beyondScreen);
    try {
      final x = await (_session ??= _open());
      await x.writeCardinals(x.rootWindow, modeAtom, [
        gameServer,
        width.clamp(smallest, beyondScreen),
        height.clamp(smallest, beyondScreen),
        0,
      ]);
    } on Object catch (e) {
      _session = null;
      throw GameResolutionException('$e');
    }
  }

  @override
  Future<void> dispose() async {
    final session = _session;
    _session = null;
    try {
      await (await session)?.close();
    } on Object catch (e) {
      Log.perf.warning('X11 session close failed', e);
    }
  }
}
