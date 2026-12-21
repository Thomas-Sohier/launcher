// Games of the emulated consoles (EmuDeck layout), read offline: the ROMs of
// each system below `~/Emulation/roms/<folder>`, started by the first emulator
// of the system that is installed (`<emulator> <rom>`, argv, no shell). A
// system without an emulator lists nothing. There is no local cover: tiles
// keep their placeholder, and nothing touches the network.

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/emulated_system.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';

class EmulatorLibrary implements AppSourcePort {
  EmulatorLibrary(this.environment, {this.systems = emulatedSystems});

  final SourceEnvironment environment;
  final List<EmulatedSystem> systems;

  /// Dump tags in file names: `[0100152000022000]`, `(USA)`.
  static final _tags = RegExp(r'\[[^\]]*\]|\([^)]*\)');

  @override
  CatalogSourceKind get kind => CatalogSourceKind.emulation;

  @override
  Future<List<SourceApplication>> scan() async {
    final applications = <SourceApplication>[];
    for (final system in systems) {
      final command = await _emulator(system);
      if (command == null) continue;
      final folder = Directory(
        p.join(environment.home, 'Emulation', 'roms', system.folder),
      );
      final List<FileSystemEntity> files;
      try {
        files = await folder.list(followLinks: false).toList();
      } on FileSystemException {
        continue;
      }
      for (final file in files) {
        if (file is! File ||
            !system.extensions.contains(p.extension(file.path).toLowerCase())) {
          continue;
        }
        final name = p.basename(file.path);
        applications.add(
          SourceApplication(
            sourceId: '${system.id}:$name',
            title: _title(name),
            launchSpec: ApplicationLaunchSpec(
              executable: command.first,
              arguments: [...command.skip(1), file.path],
            ),
          ),
        );
      }
    }
    return applications
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  Future<List<String>?> _emulator(EmulatedSystem system) async {
    for (final candidate in system.emulators) {
      final command = await candidate.command(environment);
      if (command != null) return command;
    }
    return null;
  }

  /// `Mario Kart 8 Deluxe [0100152000022000].nsp` → `Mario Kart 8 Deluxe`.
  static String _title(String fileName) {
    final base = p.basenameWithoutExtension(fileName);
    final clean = base.replaceAll(_tags, ' ').split(RegExp(r'\s+')).join(' ');
    return clean.trim().isEmpty ? base : clean.trim();
  }

  @override
  Future<GameArtwork?> artwork(SourceApplication application) async => null;
}
