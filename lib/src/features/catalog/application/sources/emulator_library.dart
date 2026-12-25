// Games of the emulated consoles (EmuDeck layout), read offline: the ROMs of
// each system below `~/Emulation/roms/<folder>`, started by the first emulator
// of the system that is installed (`<emulator> <rom>`, argv, no shell). A
// system without an emulator lists nothing. Covers come from the system's
// cover service (Switch: tinfoil.media, by title id), stored once in the
// shared content-addressed [EmulatorLibrary.artworkCache] and indexed by URL
// in [EmulatorLibrary.coverCache]; offline, tiles keep their placeholder.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/emulated_system.dart';
import 'package:switch_launcher/src/features/catalog/application/sources/source_environment.dart';
import 'package:switch_launcher/src/features/games/models/game_executable.dart';
import 'package:switch_launcher/src/shared/assets/artwork_cache.dart';
import 'package:switch_launcher/src/shared/assets/image_bytes.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/storage/json_state_store.dart';
import 'package:switch_launcher/src/shared/system/store_exception.dart';

/// Downloads [url]; null on any failure.
typedef CoverDownloader = Future<Uint8List?> Function(Uri url);

class EmulatorLibrary implements AppSourcePort {
  EmulatorLibrary(
    this.environment, {
    this.systems = emulatedSystems,
    this.download,
    String? coverCache,
    String? artworkCache,
  }) : coverCache =
           coverCache ??
           p.join(environment.dataHome, 'switch-launcher', 'covers'),
       artworkCache =
           artworkCache ??
           p.join(
             coverCache ??
                 p.join(environment.dataHome, 'switch-launcher', 'covers'),
             'artwork',
           );

  final SourceEnvironment environment;
  final List<EmulatedSystem> systems;

  /// Null: covers already indexed in [coverCache] and present in [artworkCache]
  /// are shown, nothing new is fetched.
  final CoverDownloader? download;

  /// Directory holding the `URL → <sha1>.img` JSON index (`index.json`).
  /// Kept outside [artworkCache] so cache pruning never deletes the index.
  final String coverCache;

  /// Content-addressed artwork directory (`<sha1>.img`) shared with the tile
  /// cache so downloaded cover bytes are stored only once on disk.
  final String artworkCache;

  /// Path to the `URL → <sha1>.img` JSON index file.
  String get coverIndexPath => p.join(coverCache, 'index.json');

  late final FileJsonStateStore<Map<String, String>> _indexStore =
      FileJsonStateStore(
        fileName: 'index.json',
        path: coverIndexPath,
        fallback: const {},
        decode: _decodeIndex,
        encode: (value) => value,
        logger: Log.catalog,
        label: 'emulator cover index',
      );

  Future<Map<String, String>>? _indexLoad;
  Future<void> _indexWrite = Future.value();

  /// Dump tags in file names: `[0100152000022000]`, `(USA)`.
  static final _tags = RegExp(r'\[[^\]]*\]|\([^)]*\)');

  static Map<String, String> _decodeIndex(Object? raw) {
    if (raw is! Map) return const {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }

  static bool _isSafeFileName(String name) =>
      name.isNotEmpty &&
      name != '.' &&
      name != '..' &&
      p.basename(name) == name;

  Future<Map<String, String>> _loadIndex() =>
      _indexLoad ??= _indexStore.read().then(Map.of);

  Future<void> _recordIndexEntry(String urlKey, String fileName) {
    // Serialize index updates so concurrent artwork fetches never race on the
    // sibling `.part` file or overwrite each other's entries.
    final write = _indexWrite.then((_) async {
      final index = await _loadIndex();
      if (index[urlKey] == fileName) return;
      index[urlKey] = fileName;
      try {
        await _indexStore.write(Map.unmodifiable(index));
      } on StoreException {
        // Shown this time, fetched again next scan.
      }
    });
    _indexWrite = write;
    return write;
  }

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
    final urlKey = url.toString();
    // Look up the URL in the JSON index and read the shared content-addressed
    // `<sha1>.img` file directly so cover bytes are stored only once on disk
    // and rescans work offline without hitting the network.
    final index = await _loadIndex();
    final indexed = index[urlKey];
    if (indexed != null && _isSafeFileName(indexed)) {
      final file = File(p.join(artworkCache, indexed));
      try {
        if (await file.exists()) return GameArtwork(await file.readAsBytes());
      } on FileSystemException {
        return null;
      }
    }
    final bytes = await download?.call(url);
    if (bytes == null || !isValidArtworkBytes(bytes)) {
      return null;
    }
    final cachedPath = await cacheArtworkBytes(artworkCache, bytes);
    if (cachedPath != null) {
      await _recordIndexEntry(urlKey, p.basename(cachedPath));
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
