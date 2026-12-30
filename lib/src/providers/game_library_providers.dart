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
import 'package:switch_launcher/src/features/games/application/exe_runner_resolver.dart';
import 'package:switch_launcher/src/features/games/application/file_browser_port.dart';
import 'package:switch_launcher/src/features/games/application/game_library_port.dart';
import 'package:switch_launcher/src/features/games/application/linux_game_library.dart';
import 'package:switch_launcher/src/features/games/application/macos_game_library.dart';
import 'package:switch_launcher/src/features/games/application/windows_game_library.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

Future<ResolvedExeRunner> _defaultResolveExeRunner(String configured) {
  if (Platform.isLinux) {
    return resolveExeRunner(
      configured: configured,
      environment: Platform.environment,
    );
  }
  final trimmed = configured.trim();
  return Future.value(
    trimmed.isEmpty ? const NoExeRunner() : ManualExeRunner(trimmed),
  );
}

/// Default runner resolver; `test/flutter_test_config.dart` replaces it so
/// tests never depend on whether `umu-run` or `wine` is installed on the host.
Future<ResolvedExeRunner> Function(String configured) resolvePlatformExeRunner =
    _defaultResolveExeRunner;

final resolvedExeRunnerProvider = FutureProvider<ResolvedExeRunner>((ref) {
  final configured = ref.watch(
    settingsProvider.select((s) => s.sources.exeRunner),
  );
  return resolvePlatformExeRunner(configured);
});

/// Effective Windows `.exe` runner command: the resolved automatic/manual
/// runner once available, falling back to the raw configured value while
/// resolution is pending.
final effectiveExeRunnerProvider = Provider<String>(
  (ref) =>
      ref.watch(resolvedExeRunnerProvider).value?.command ??
      ref.watch(settingsProvider.select((s) => s.sources.exeRunner)),
);

final gameLibraryPortProvider = Provider<GameLibraryPort>((ref) {
  if (Platform.isLinux) {
    return LinuxGameLibrary(
      windowsRunner: ref.watch(effectiveExeRunnerProvider),
      environment: Platform.environment,
    );
  }
  if (Platform.isWindows) {
    return WindowsGameLibrary(environment: Platform.environment);
  }
  if (Platform.isMacOS) {
    return MacOsGameLibrary(environment: Platform.environment);
  }
  // Unknown platform: Settings still opens, scanning reports why it cannot.
  return const UnsupportedGameLibrary();
});

/// Generic file/folder browsing port used by Settings pickers (game folders,
/// profile picture, manual applications, WireGuard configs).
final fileBrowserPortProvider = Provider<FileBrowserPort>((ref) {
  final library = ref.watch(gameLibraryPortProvider);
  if (library is FileBrowserPort) return library as FileBrowserPort;
  return const UnsupportedFileBrowser();
});
