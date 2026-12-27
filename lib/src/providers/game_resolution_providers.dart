// Size Steam games draw in, Riverpod. The only file that picks the backend.

import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/features/game_resolution/game_resolution_port.dart';
import 'package:switch_launcher/src/features/game_resolution/game_resolution_session.dart';
import 'package:switch_launcher/src/features/game_resolution/gamescope_game_resolution.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';

GameResolutionPort platformGameResolution() =>
    Platform.isLinux &&
        isGamescopeSession(Platform.environment) &&
        // Otherwise the games share the display of the launcher.
        Platform.environment['STEAM_MULTIPLE_XWAYLANDS'] == '1'
    ? GamescopeGameResolution(
        openSession: () => LinuxX11Session.open(watchEvents: false),
      )
    : const UnsupportedGameResolution();

/// Default factory; `test/flutter_test_config.dart` replaces it.
GameResolutionPort Function() createGameResolutionPort = platformGameResolution;

final gameResolutionPortProvider = Provider<GameResolutionPort>((ref) {
  final port = createGameResolutionPort();
  ref.onDispose(port.dispose);
  return port;
});

/// The launcher fills the screen: its own size is the screen's.
final screenPixelsProvider = Provider<PixelSize? Function()>(
  (_) => () {
    final size = PlatformDispatcher.instance.implicitView?.physicalSize;
    return size == null || size.isEmpty
        ? null
        : (width: size.width.round(), height: size.height.round());
  },
);

final gameResolutionSessionProvider = Provider<GameResolutionSession>(
  (ref) => GameResolutionSession(
    ref.watch(gameResolutionPortProvider),
    screen: ref.watch(screenPixelsProvider),
  ),
);
