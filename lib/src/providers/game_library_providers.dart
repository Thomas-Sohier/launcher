// Local game library, Riverpod-wrapped.
//
// This is the *only* place that knows which game-library backends exist,
// mirroring `powerPortProvider`. Settings and the catalogue depend on the
// `GameLibraryPort` contract, so tests inject a fake and never walk the disk
// of the machine running them.
//
// Adding a target later: write `<os>_game_library.dart` next to the games
// feature (extend `FileSystemGameLibrary` when `dart:io` reaches its disks,
// declaring what a game looks like there), add one branch below, add its scan
// and launch tests.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/linux_game_library.dart';
import 'package:switch_launcher/src/features/games/application/macos_game_library.dart';
import 'package:switch_launcher/src/features/games/application/windows_game_library.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

final gameLibraryPortProvider = Provider<GameLibraryPort>((ref) {
  if (Platform.isLinux) {
    return LinuxGameLibrary(
      windowsRunner: ref.watch(settingsProvider.select((s) => s.exeRunner)),
      fsr4Upgrade: ref.watch(settingsProvider.select((s) => s.fsr4Upgrade)),
      environment: Platform.environment,
    );
  }
  if (Platform.isWindows) {
    return WindowsGameLibrary(environment: Platform.environment);
  }
  if (Platform.isMacOS) {
    return MacOsGameLibrary(environment: Platform.environment);
  }
  // Unknown platform: Settings still opens, browsing reports why it cannot.
  return const UnsupportedGameLibrary();
});
