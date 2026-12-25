import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

const _usage = '''
Fetches and caches Flutter embedder artifacts (flutter_embedder.h and
libflutter_engine.so) matching the local Flutter SDK engine revision.

Usage: dart run tool/fetch_flutter_engine.dart [options]

  --mode <debug|profile|release|all>  engine build mode (default: release)
  --flutter-root <path>               override FLUTTER_ROOT
  --engine-version <sha>              override engine revision SHA
  --out <dir>                         cache root (default: build/flutter_engine)
  --dry-run                           print actions and URLs without writing
  --print-urls                        print only download URLs, one per line
  --no-download                       use local caches only, do not download
  --force                             re-copy or re-download existing files
  --pin                               record the SHA-256 of the release
                                      downloads of this revision in
                                      tool/flutter_engine_pins.json
  -h, --help                          show this help''';

/// Build mode for the Linux x64 Flutter embedder engine binary.
enum EngineMode {
  debug('debug', 'linux-x64'),
  profile('profile', 'linux-x64-profile'),
  release('release', 'linux-x64-release');

  const EngineMode(this.name, this.storageDirectory);

  /// CLI / output directory name.
  final String name;

  /// Artifact directory inside Flutter's cache and release bucket.
  final String storageDirectory;

  static EngineMode? parse(String value) {
    for (final mode in EngineMode.values) {
      if (mode.name == value) return mode;
    }
    return null;
  }
}

/// Release engine: Google publishes no release embedder, so it comes from
/// ardera/flutter-ci, and its header from flutter/flutter. Both are checked
/// against the SHA-256 recorded for the revision in [kEnginePinsPath].
const kReleaseEngineArchive = 'engine-x64-generic-release.tar.xz';
const kReleaseEngineHeader = 'embedder.h';
const kEnginePinsPath = 'tool/flutter_engine_pins.json';

/// Download URLs of the release archive and header, in that order.
List<String> releaseEngineUrls(String revision) {
  const ardera = 'https://github.com/ardera/flutter-ci/releases/download';
  const flutter = 'https://raw.githubusercontent.com/flutter/flutter';
  const embedder = 'engine/src/flutter/shell/platform/embedder';
  return <String>[
    '$ardera/engine/$revision/$kReleaseEngineArchive',
    '$flutter/$revision/$embedder/$kReleaseEngineHeader',
  ];
}

/// `{revision: {file name: SHA-256}}`; empty when there is no file.
Map<String, Map<String, String>> readEnginePins(String path) {
  final file = File(path);
  if (!file.existsSync()) return <String, Map<String, String>>{};
  try {
    final decoded = jsonDecode(file.readAsStringSync());
    return <String, Map<String, String>>{
      for (final MapEntry(:key, :value)
          in (decoded as Map<String, Object?>).entries)
        key: (value! as Map<String, Object?>).cast<String, String>(),
    };
  } on Object catch (error) {
    throw FetchEngineException('Unreadable pin file $path: $error');
  }
}

/// Required embedder artifact filenames.
const List<String> kRequiredEngineFiles = <String>[
  'flutter_embedder.h',
  'libflutter_engine.so',
];

/// Default storage base URL matching Flutter's `FLUTTER_STORAGE_BASE_URL`.
const String kDefaultFlutterStorageBaseUrl = 'https://storage.googleapis.com';

/// Parsed CLI options for [fetchEngine].
final class FetchEngineOptions {
  const FetchEngineOptions({
    required this.modes,
    required this.outputRoot,
    this.flutterRootOverride,
    this.engineVersionOverride,
    this.dryRun = false,
    this.printUrls = false,
    this.noDownload = false,
    this.force = false,
    this.showHelp = false,
    this.pin = false,
    this.pinsPath = kEnginePinsPath,
  });

  final List<EngineMode> modes;
  final String outputRoot;
  final String? flutterRootOverride;
  final String? engineVersionOverride;
  final bool dryRun;
  final bool printUrls;
  final bool noDownload;
  final bool force;
  final bool showHelp;

  /// Record the hashes of this revision's release downloads.
  final bool pin;
  final String pinsPath;
}

/// Status of fetching a single [EngineMode].
enum FetchEngineStatus { alreadyCached, copiedFromLocal, downloaded, dryRun }

/// Result for a single [EngineMode].
final class FetchEngineModeResult {
  const FetchEngineModeResult({
    required this.mode,
    required this.revision,
    required this.destinationDir,
    required this.status,
    required this.urls,
    this.source,
    this.missingFiles = const <String>[],
  });

  final EngineMode mode;
  final String revision;
  final String destinationDir;
  final FetchEngineStatus status;
  final List<String> urls;
  final String? source;
  final List<String> missingFiles;
}

/// Thrown when engine resolution or fetching cannot complete.
final class FetchEngineException implements Exception {
  const FetchEngineException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Callback used to download [url] to [destinationFile]. Returns true on
/// HTTP 200 success, false if the artifact was not found or unavailable.
typedef EngineDownloader = Future<bool> Function(Uri url, File destinationFile);

/// Callback used to extract [archiveFile] into [destinationDir].
typedef EngineExtractor =
    Future<void> Function(File archiveFile, Directory destinationDir);

Future<void> main(List<String> arguments) async {
  final FetchEngineOptions options;
  try {
    options = parseFetchArgs(arguments);
  } on FormatException catch (error) {
    stderr.writeln(error.message);
    stderr.writeln(_usage);
    exitCode = 64;
    return;
  }

  if (options.showHelp) {
    stdout.writeln(_usage);
    return;
  }

  try {
    final results = await fetchEngine(
      options: options,
      environment: Platform.environment,
    );
    if (options.printUrls) {
      for (final result in results) {
        for (final url in result.urls) {
          stdout.writeln(url);
        }
      }
      return;
    }
    for (final result in results) {
      _writeResult(result, stdout);
    }
  } on FetchEngineException catch (error) {
    stderr.writeln('Error: ${error.message}');
    exitCode = 1;
  }
}

/// Parses CLI arguments for `tool/fetch_flutter_engine.dart`.
FetchEngineOptions parseFetchArgs(List<String> arguments) {
  var modes = <EngineMode>[EngineMode.release];
  var outputRoot = p.join('build', 'flutter_engine');
  String? flutterRootOverride;
  String? engineVersionOverride;
  var dryRun = false;
  var printUrls = false;
  var noDownload = false;
  var force = false;
  var showHelp = false;
  var pin = false;

  String requireValue(int index, String flag) {
    if (index + 1 >= arguments.length) {
      throw FormatException('$flag requires a value.');
    }
    return arguments[index + 1];
  }

  for (var i = 0; i < arguments.length; i++) {
    final arg = arguments[i];
    if (arg == '-h' || arg == '--help') {
      showHelp = true;
    } else if (arg == '--dry-run') {
      dryRun = true;
    } else if (arg == '--print-urls') {
      printUrls = true;
    } else if (arg == '--no-download') {
      noDownload = true;
    } else if (arg == '--force') {
      force = true;
    } else if (arg == '--pin') {
      pin = true;
    } else if (arg == '--mode' || arg.startsWith('--mode=')) {
      final value = arg.contains('=')
          ? arg.substring('--mode='.length)
          : requireValue(i++, '--mode');
      modes = _parseModes(value);
    } else if (arg == '--flutter-root' || arg.startsWith('--flutter-root=')) {
      flutterRootOverride = arg.contains('=')
          ? arg.substring('--flutter-root='.length)
          : requireValue(i++, '--flutter-root');
    } else if (arg == '--engine-version' ||
        arg.startsWith('--engine-version=')) {
      engineVersionOverride = arg.contains('=')
          ? arg.substring('--engine-version='.length)
          : requireValue(i++, '--engine-version');
    } else if (arg == '--out' || arg.startsWith('--out=')) {
      outputRoot = arg.contains('=')
          ? arg.substring('--out='.length)
          : requireValue(i++, '--out');
    } else {
      throw FormatException('Unknown option: $arg');
    }
  }

  return FetchEngineOptions(
    modes: modes,
    outputRoot: outputRoot,
    flutterRootOverride: flutterRootOverride,
    engineVersionOverride: engineVersionOverride,
    dryRun: dryRun,
    printUrls: printUrls,
    noDownload: noDownload,
    force: force,
    showHelp: showHelp,
    pin: pin,
  );
}

List<EngineMode> _parseModes(String value) {
  if (value == 'all') return List<EngineMode>.unmodifiable(EngineMode.values);
  final mode = EngineMode.parse(value);
  if (mode == null) {
    throw FormatException(
      'Invalid mode "$value". Expected debug, profile, release, or all.',
    );
  }
  return List<EngineMode>.unmodifiable(<EngineMode>[mode]);
}

/// Resolves the Flutter SDK root directory from CLI override, `FLUTTER_ROOT`,
/// `$HOME/flutter`, or `flutter` on `PATH`.
String? resolveFlutterRoot({
  String? overridePath,
  required Map<String, String> environment,
  bool Function(String path)? directoryExists,
  String? Function(String executable, Map<String, String> env)? whichResolver,
  String Function(String path)? resolveSymbolicLinks,
}) {
  final exists =
      directoryExists ?? ((String path) => Directory(path).existsSync());
  final resolveLink =
      resolveSymbolicLinks ??
      ((String path) => File(path).resolveSymbolicLinksSync());

  final candidates = <String>[];
  if (overridePath != null && overridePath.isNotEmpty) {
    candidates.add(overridePath);
  }
  final envRoot = environment['FLUTTER_ROOT'];
  if (envRoot != null && envRoot.isNotEmpty) {
    candidates.add(envRoot);
  }
  final home = environment['HOME'] ?? environment['USERPROFILE'];
  if (home != null && home.isNotEmpty) {
    candidates.add(p.join(home, 'flutter'));
  }

  for (final candidate in candidates) {
    final normalized = p.normalize(candidate);
    if (exists(normalized)) return normalized;
  }

  final fromPath = (whichResolver ?? _findExecutableOnPath)(
    Platform.isWindows ? 'flutter.bat' : 'flutter',
    environment,
  );
  if (fromPath != null) {
    final realExecutable = resolveLink(fromPath);
    final binDir = p.dirname(realExecutable);
    final rootDir = p.dirname(binDir);
    if (exists(rootDir)) return rootDir;
  }
  return null;
}

String? _findExecutableOnPath(
  String executable,
  Map<String, String> environment,
) {
  final pathVar = environment['PATH'] ?? environment['Path'];
  if (pathVar == null || pathVar.isEmpty) return null;
  final separator = Platform.isWindows ? ';' : ':';
  for (final entry in pathVar.split(separator)) {
    if (entry.isEmpty) continue;
    final candidate = p.join(entry, executable);
    if (File(candidate).existsSync()) return candidate;
  }
  return null;
}

/// Reads the engine revision SHA from `<flutterRoot>/bin/internal/engine.version`.
String readEngineRevision(String flutterRoot) {
  final versionFile = File(
    p.join(flutterRoot, 'bin', 'internal', 'engine.version'),
  );
  if (!versionFile.existsSync()) {
    throw FetchEngineException(
      'Could not find engine.version at ${versionFile.path}. '
      'Check FLUTTER_ROOT or pass --engine-version=<sha>.',
    );
  }
  final revision = versionFile.readAsStringSync().trim();
  if (revision.isEmpty || !RegExp(r'^[0-9a-fA-F]{7,64}$').hasMatch(revision)) {
    throw FetchEngineException(
      'Invalid engine revision "$revision" in ${versionFile.path}.',
    );
  }
  return revision;
}

/// Returns candidate download URLs for [revision] and [mode].
List<String> engineEmbedderUrls({
  required String revision,
  required EngineMode mode,
  String? storageBaseUrl,
}) {
  final base = (storageBaseUrl != null && storageBaseUrl.isNotEmpty)
      ? storageBaseUrl.replaceAll(RegExp(r'/+$'), '')
      : kDefaultFlutterStorageBaseUrl;
  final prefix =
      '$base/flutter_infra_release/flutter/$revision/${mode.storageDirectory}';
  return <String>[
    '$prefix/linux-x64-embedder',
    '$prefix/linux-x64-embedder.zip',
  ];
}

/// Returns local directories that may already contain cached embedder files.
List<String> localEngineCandidates({
  String? flutterRoot,
  required EngineMode mode,
}) {
  return <String>[
    if (flutterRoot != null)
      p.join(
        flutterRoot,
        'bin',
        'cache',
        'artifacts',
        'engine',
        mode.storageDirectory,
      ),
  ];
}

/// Returns the destination directory for [revision] and [mode].
String engineDestinationDir({
  required String outputRoot,
  required String revision,
  required EngineMode mode,
}) {
  return p.join(outputRoot, revision, mode.name);
}

/// Fetches (or inspects in `--dry-run` / `--print-urls`) the requested modes.
Future<List<FetchEngineModeResult>> fetchEngine({
  required FetchEngineOptions options,
  required Map<String, String> environment,
  EngineDownloader? downloader,
  EngineExtractor? extractor,
}) async {
  final flutterRoot = resolveFlutterRoot(
    overridePath: options.flutterRootOverride,
    environment: environment,
  );
  final revision =
      options.engineVersionOverride ??
      (flutterRoot != null
          ? readEngineRevision(flutterRoot)
          : throw const FetchEngineException(
              'Could not locate Flutter SDK. Set FLUTTER_ROOT, pass '
              '--flutter-root=<path>, or pass --engine-version=<sha>.',
            ));

  final storageBaseUrl = environment['FLUTTER_STORAGE_BASE_URL'];
  final effectiveDownloader = downloader ?? _downloadFile;
  final effectiveExtractor = extractor ?? _extractZip;

  final results = <FetchEngineModeResult>[];
  for (final mode in options.modes) {
    final destinationDir = engineDestinationDir(
      outputRoot: options.outputRoot,
      revision: revision,
      mode: mode,
    );
    final release = mode == EngineMode.release;
    final urls = release
        ? releaseEngineUrls(revision)
        : engineEmbedderUrls(
            revision: revision,
            mode: mode,
            storageBaseUrl: storageBaseUrl,
          );
    final candidates = localEngineCandidates(
      flutterRoot: flutterRoot,
      mode: mode,
    );

    if (options.printUrls || options.dryRun) {
      final missing = _missingFiles(destinationDir);
      results.add(
        FetchEngineModeResult(
          mode: mode,
          revision: revision,
          destinationDir: destinationDir,
          status: FetchEngineStatus.dryRun,
          urls: urls,
          source: missing.isEmpty
              ? destinationDir
              : _findCompleteDir(candidates),
          missingFiles: missing,
        ),
      );
      continue;
    }

    // --pin downloads again: the hashes come from the network, not a cache.
    final repin = release && options.pin;
    if (!options.force && !repin && _missingFiles(destinationDir).isEmpty) {
      results.add(
        FetchEngineModeResult(
          mode: mode,
          revision: revision,
          destinationDir: destinationDir,
          status: FetchEngineStatus.alreadyCached,
          urls: urls,
          source: destinationDir,
        ),
      );
      continue;
    }

    final dest = Directory(destinationDir)..createSync(recursive: true);

    // 1. Try copying from local caches first.
    final localMatch = repin ? null : _findCompleteDir(candidates);
    if (localMatch != null) {
      _copyRequiredFiles(localMatch, dest.path);
      results.add(
        FetchEngineModeResult(
          mode: mode,
          revision: revision,
          destinationDir: dest.path,
          status: FetchEngineStatus.copiedFromLocal,
          urls: urls,
          source: localMatch,
        ),
      );
      continue;
    }

    // Copy any partial matches (for example flutter_embedder.h if present).
    // Not for release: its header is downloaded and checked with the engine.
    for (final candidate in release ? const <String>[] : candidates) {
      if (!Directory(candidate).existsSync()) continue;
      for (final filename in kRequiredEngineFiles) {
        final sourceFile = File(p.join(candidate, filename));
        final targetFile = File(p.join(dest.path, filename));
        if (sourceFile.existsSync() &&
            (options.force || !targetFile.existsSync())) {
          sourceFile.copySync(targetFile.path);
        }
      }
    }

    final stillMissing = _missingFiles(dest.path);
    if (stillMissing.isEmpty && !repin) {
      results.add(
        FetchEngineModeResult(
          mode: mode,
          revision: revision,
          destinationDir: dest.path,
          status: FetchEngineStatus.copiedFromLocal,
          urls: urls,
          source: 'local caches',
        ),
      );
      continue;
    }

    if (options.noDownload) {
      throw FetchEngineException(
        'Missing ${stillMissing.join(', ')} for engine $revision (${mode.name}) '
        'in local caches (${candidates.join(', ')}).\n'
        'Download manually from one of:\n  ${urls.join('\n  ')}\n'
        'and extract into ${dest.path}.',
      );
    }

    if (release) {
      await _fetchReleaseEngine(
        revision: revision,
        destinationDir: dest.path,
        options: options,
        downloader: effectiveDownloader,
        extractor: extractor ?? _extractTarXz,
      );
      results.add(
        FetchEngineModeResult(
          mode: mode,
          revision: revision,
          destinationDir: dest.path,
          status: FetchEngineStatus.downloaded,
          urls: urls,
          source: urls.first,
        ),
      );
      continue;
    }

    // 2. Download archive from Flutter infra release bucket.
    final tempDir = await Directory.systemTemp.createTemp('flutter_embedder_');
    try {
      final archiveFile = File(p.join(tempDir.path, 'linux-x64-embedder.zip'));
      final extractDir = Directory(p.join(tempDir.path, 'extract'))
        ..createSync(recursive: true);

      String? downloadedFrom;
      final errors = <String>[];
      for (final urlString in urls) {
        final uri = Uri.parse(urlString);
        try {
          if (await effectiveDownloader(uri, archiveFile)) {
            downloadedFrom = urlString;
            break;
          }
          errors.add('$urlString -> not found');
        } on Object catch (error) {
          errors.add('$urlString -> $error');
        }
      }

      if (downloadedFrom == null) {
        throw FetchEngineException(
          'Failed to download Flutter embedder for $revision (${mode.name}).\n'
          'Attempted URLs:\n  ${errors.join('\n  ')}\n'
          'You can place ${kRequiredEngineFiles.join(' and ')} directly into '
          '${dest.path} and re-run with --no-download.',
        );
      }

      await effectiveExtractor(archiveFile, extractDir);
      _collectExtractedFiles(extractDir, dest.path);

      final postExtractMissing = _missingFiles(dest.path);
      if (postExtractMissing.isNotEmpty) {
        throw FetchEngineException(
          'Downloaded archive $downloadedFrom did not contain: '
          '${postExtractMissing.join(', ')}.',
        );
      }

      results.add(
        FetchEngineModeResult(
          mode: mode,
          revision: revision,
          destinationDir: dest.path,
          status: FetchEngineStatus.downloaded,
          urls: urls,
          source: downloadedFrom,
        ),
      );
    } finally {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    }
  }
  return results;
}

Future<void> _fetchReleaseEngine({
  required String revision,
  required String destinationDir,
  required FetchEngineOptions options,
  required EngineDownloader downloader,
  required EngineExtractor extractor,
}) async {
  final pins = readEnginePins(options.pinsPath);
  final pinned = pins[revision];
  if (pinned == null && !options.pin) {
    throw FetchEngineException(
      'Engine revision $revision is not pinned in ${options.pinsPath}. '
      'After checking where it comes from, record its hashes with:\n'
      '  dart run tool/fetch_flutter_engine.dart --pin',
    );
  }
  final tempDir = await Directory.systemTemp.createTemp('flutter_embedder_');
  try {
    final files = <String, File>{};
    final hashes = <String, String>{};
    final names = <String>[kReleaseEngineArchive, kReleaseEngineHeader];
    final urls = releaseEngineUrls(revision);
    for (var i = 0; i < names.length; i++) {
      final file = File(p.join(tempDir.path, names[i]));
      bool found;
      try {
        found = await downloader(Uri.parse(urls[i]), file);
      } on Object catch (error) {
        throw FetchEngineException('Failed to download ${urls[i]}: $error');
      }
      if (!found) {
        throw FetchEngineException('Not found: ${urls[i]}');
      }
      final hash = (await sha256.bind(file.openRead()).first).toString();
      if (!options.pin && pinned?[names[i]] != hash) {
        throw FetchEngineException(
          'SHA-256 mismatch for ${urls[i]}: expected ${pinned?[names[i]]}, '
          'got $hash.',
        );
      }
      files[names[i]] = file;
      hashes[names[i]] = hash;
    }

    final extractDir = Directory(p.join(tempDir.path, 'extract'))..createSync();
    await extractor(files[kReleaseEngineArchive]!, extractDir);
    files[kReleaseEngineHeader]!.copySync(
      p.join(destinationDir, 'flutter_embedder.h'),
    );
    _collectExtractedFiles(extractDir, destinationDir);
    final missing = _missingFiles(destinationDir);
    if (missing.isNotEmpty) {
      throw FetchEngineException(
        'The release engine archive did not contain: ${missing.join(', ')}.',
      );
    }

    if (options.pin) {
      pins[revision] = hashes;
      File(options.pinsPath).writeAsStringSync(
        '${const JsonEncoder.withIndent('  ').convert(pins)}\n',
      );
      stdout.writeln('Pinned engine $revision in ${options.pinsPath}: $hashes');
    }
  } finally {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  }
}

Future<void> _extractTarXz(File archiveFile, Directory destinationDir) async {
  final result = await _tryRun('tar', <String>[
    '-xJf',
    archiveFile.path,
    '-C',
    destinationDir.path,
  ]);
  if (result != 0) {
    throw const FetchEngineException(
      'Unable to extract the release engine archive with `tar -xJf`.',
    );
  }
}

List<String> _missingFiles(String dirPath) {
  final dir = Directory(dirPath);
  if (!dir.existsSync()) return List<String>.from(kRequiredEngineFiles);
  return <String>[
    for (final filename in kRequiredEngineFiles)
      if (!File(p.join(dirPath, filename)).existsSync()) filename,
  ];
}

String? _findCompleteDir(List<String> candidates) {
  for (final candidate in candidates) {
    if (_missingFiles(candidate).isEmpty) return candidate;
  }
  return null;
}

void _copyRequiredFiles(String sourceDir, String destinationDir) {
  for (final filename in kRequiredEngineFiles) {
    final source = File(p.join(sourceDir, filename));
    source.copySync(p.join(destinationDir, filename));
  }
}

void _collectExtractedFiles(Directory extractDir, String destinationDir) {
  for (final entity in extractDir.listSync(recursive: true)) {
    if (entity is! File) continue;
    final name = p.basename(entity.path);
    if (name == 'libflutter_engine.so' || name == 'flutter_embedder.h') {
      final targetPath = p.join(destinationDir, name);
      entity.copySync(targetPath);
    }
    // Some archives name the header `embedder.h`.
    if (name == 'embedder.h') {
      final targetPath = p.join(destinationDir, 'flutter_embedder.h');
      if (!File(targetPath).existsSync()) {
        entity.copySync(targetPath);
      }
    }
  }
}

Future<bool> _downloadFile(Uri url, File destinationFile) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(url);
    final response = await request.close();
    if (response.statusCode == HttpStatus.notFound) {
      await response.drain<void>();
      return false;
    }
    if (response.statusCode != HttpStatus.ok) {
      await response.drain<void>();
      throw FetchEngineException('HTTP ${response.statusCode}');
    }
    final sink = destinationFile.openWrite();
    try {
      await response.pipe(sink);
    } finally {
      await sink.close();
    }
    return true;
  } finally {
    client.close();
  }
}

Future<void> _extractZip(File archiveFile, Directory destinationDir) async {
  // Prefer `unzip` when installed; fall back to `python3` zipfile (stdlib).
  final unzipResult = await _tryRun('unzip', <String>[
    '-o',
    archiveFile.path,
    '-d',
    destinationDir.path,
  ]);
  if (unzipResult == 0) return;

  const pythonSnippet =
      'import sys, zipfile; '
      'zf = zipfile.ZipFile(sys.argv[1]); '
      'zf.extractall(sys.argv[2]); '
      'zf.close()';
  final pythonResult = await _tryRun('python3', <String>[
    '-c',
    pythonSnippet,
    archiveFile.path,
    destinationDir.path,
  ]);
  if (pythonResult == 0) return;

  throw const FetchEngineException(
    'Unable to extract embedder archive: neither `unzip` nor `python3` succeeded.',
  );
}

Future<int> _tryRun(String executable, List<String> arguments) async {
  try {
    final process = await Process.run(executable, arguments);
    return process.exitCode;
  } on ProcessException {
    return -1;
  }
}

void _writeResult(FetchEngineModeResult result, IOSink sink) {
  switch (result.status) {
    case FetchEngineStatus.alreadyCached:
      sink.writeln(
        '[${result.mode.name}] cached: ${result.destinationDir} '
        '(engine ${result.revision})',
      );
    case FetchEngineStatus.copiedFromLocal:
      sink.writeln(
        '[${result.mode.name}] copied from ${result.source} -> '
        '${result.destinationDir}',
      );
    case FetchEngineStatus.downloaded:
      sink.writeln(
        '[${result.mode.name}] downloaded from ${result.source} -> '
        '${result.destinationDir}',
      );
    case FetchEngineStatus.dryRun:
      final state = result.missingFiles.isEmpty
          ? 'ready (${result.destinationDir})'
          : result.source != null
          ? 'local cache hit (${result.source})'
          : 'missing (${result.missingFiles.join(', ')})';
      sink.writeln(
        '[${result.mode.name}] engine=${result.revision} '
        'dest=${result.destinationDir} status=$state',
      );
      for (final url in result.urls) {
        sink.writeln('  url: $url');
      }
  }
}
