// Games of the emulated consoles (EmuDeck layout), read offline: the ROMs of
// each system below `~/Emulation/roms/<folder>`, started by the first emulator
// of the system that is installed (`<emulator> <rom>`, argv, no shell). A
// system without an emulator lists nothing. Covers come from the system's
// cover service (Switch: tinfoil.media, by title id), downloaded once into
// [EmulatorLibrary.coverCache]; offline, tiles keep their placeholder.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/emulated_system.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/shared/assets/image_bytes.dart';

/// Downloads [url]; null on any failure.
typedef CoverDownloader = Future<Uint8List?> Function(Uri url);

class EmulatorLibrary implements AppSourcePort {
  EmulatorLibrary(
    this.environment, {
    this.systems = emulatedSystems,
    this.download,
    String? coverCache,
  }) : coverCache =
           coverCache ??
           p.join(environment.dataHome, 'switch-launcher', 'covers');

  final SourceEnvironment environment;
  final List<EmulatedSystem> systems;

  /// Null: covers already downloaded are shown, nothing new is fetched.
  final CoverDownloader? download;

  /// `<coverCache>/<system id>/<url last segments>`, kept across scans.
  final String coverCache;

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
  Future<GameArtwork?> artwork(SourceApplication application) async {
    final split = application.sourceId.indexOf(':');
    if (split < 0) return null;
    final systemId = application.sourceId.substring(0, split);
    final system = systems.where((s) => s.id == systemId).firstOrNull;
    final url = system?.cover?.call(application.sourceId.substring(split + 1));
    if (url == null) return null;
    final file = File(
      p.join(coverCache, systemId, '${url.pathSegments.join('_')}.img'),
    );
    try {
      if (await file.exists()) return GameArtwork(await file.readAsBytes());
    } on FileSystemException {
      return null;
    }
    final bytes = await download?.call(url);
    if (bytes == null ||
        bytes.length > maxArtworkBytes ||
        !isDisplayableImage(bytes)) {
      return null;
    }
    try {
      await file.parent.create(recursive: true);
      final partial = File('${file.path}.part');
      await partial.writeAsBytes(bytes, flush: true);
      await partial.rename(file.path);
    } on FileSystemException {
      // Shown this time, fetched again next scan.
    }
    return GameArtwork(bytes);
  }
}

/// [CoverDownloader] over `dart:io`: GET, 200 only, 10 s at most.
Future<Uint8List?> httpCoverDownload(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
  try {
    final request = await client.getUrl(url);
    final response = await request.close().timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      await response.drain<void>();
      return null;
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 10))) {
      builder.add(chunk);
      if (builder.length > maxArtworkBytes) return null;
    }
    return builder.takeBytes();
  } on Object {
    return null;
  } finally {
    client.close(force: true);
  }
}
