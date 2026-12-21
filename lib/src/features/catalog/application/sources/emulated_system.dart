// What the emulation source knows about a console: where its ROMs live, which
// files are games, and which emulators can start them. A system is data; adding
// one is a new entry in [emulatedSystems], no code.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';

/// A way to start an emulator, tried in order until one is installed.
abstract class EmulatorCandidate {
  const EmulatorCandidate();

  /// The argv prefix (the ROM path is appended), or null when not installed.
  Future<List<String>?> command(SourceEnvironment environment);
}

/// A script or binary at a fixed place below `$HOME`.
class HomeEmulator extends EmulatorCandidate {
  const HomeEmulator(this.relativePath);

  final String relativePath;

  @override
  Future<List<String>?> command(SourceEnvironment environment) async {
    final path = p.join(environment.home, relativePath);
    return await File(path).exists() ? [path] : null;
  }
}

/// A program found by name in `PATH`.
class PathEmulator extends EmulatorCandidate {
  const PathEmulator(this.name);

  final String name;

  @override
  Future<List<String>?> command(SourceEnvironment environment) async {
    for (final dir in environment.executableDirs) {
      if (await File(p.join(dir, name)).exists()) return [name];
    }
    return null;
  }
}

/// A Flatpak, detected through the `.desktop` file it exports.
class FlatpakEmulator extends EmulatorCandidate {
  const FlatpakEmulator(this.appId);

  final String appId;

  @override
  Future<List<String>?> command(SourceEnvironment environment) async {
    for (final dir in environment.flatpakExports) {
      if (await File(p.join(dir, 'applications', '$appId.desktop')).exists()) {
        return ['flatpak', 'run', appId];
      }
    }
    return null;
  }
}

class EmulatedSystem {
  const EmulatedSystem({
    required this.id,
    required this.name,
    required this.folder,
    required this.extensions,
    required this.emulators,
  });

  /// Stable, part of the tile ids.
  final String id;

  /// Shown to the player.
  final String name;

  /// Below `~/Emulation/roms`.
  final String folder;

  /// Lower case, with the dot.
  final Set<String> extensions;

  /// Preferred first.
  final List<EmulatorCandidate> emulators;
}

const emulatedSystems = [
  EmulatedSystem(
    id: 'switch',
    name: 'Nintendo Switch',
    folder: 'switch',
    extensions: {'.nsp', '.xci', '.nca', '.nro'},
    emulators: [
      HomeEmulator('Applications/publish/Ryujinx.sh'),
      PathEmulator('Ryujinx'),
      FlatpakEmulator('org.ryujinx.Ryujinx'),
    ],
  ),
];
