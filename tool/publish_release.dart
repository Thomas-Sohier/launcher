// Packages and publishes a Linux x86_64 release archive to GitHub Releases.
//
// Usage: dart run tool/publish_release.dart [options]

import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

const _defaultRepo = 'Thomas-Sohier/launcher';
const _archiveName = 'switch-launcher-linux-x86_64.tar.gz';
const _checksumName = 'switch-launcher-linux-x86_64.tar.gz.sha256';
const _requiredBundleEntries = <String>[
  'switch_launcher_embedder',
  'lib/libflutter_engine.so',
  'lib/libapp.so',
  'data/icudtl.dat',
  'data/flutter_assets',
];

const _usage =
    '''
Packages the release embedder bundle and publishes a GitHub Release.

Usage: dart run tool/publish_release.dart [options]

  --skip-build          skip `dart run tool/build_embedder.dart --mode=release`
  --dry-run             build and package locally without calling `gh release`
  --repo <owner/name>   target GitHub repo (default: $_defaultRepo)
  -h, --help            show this help''';

final class _PublishOptions {
  const _PublishOptions({
    required this.skipBuild,
    required this.dryRun,
    required this.repo,
    required this.showHelp,
  });

  final bool skipBuild;
  final bool dryRun;
  final String repo;
  final bool showHelp;
}

Future<void> main(List<String> arguments) async {
  final _PublishOptions options;
  try {
    options = _parseArgs(arguments);
  } on FormatException catch (e) {
    stderr.writeln(e.message);
    stderr.writeln(_usage);
    exitCode = 64;
    return;
  }

  if (options.showHelp) {
    stdout.writeln(_usage);
    return;
  }

  final root = Directory.current.path;
  final version = _readAndVerifyVersion(root);
  final tag = 'v$version';
  stdout.writeln('==> Preparing release $tag for ${options.repo}');

  if (!options.skipBuild) {
    stdout.writeln('==> Building release embedder bundle…');
    await _runInherit('dart', [
      'run',
      'tool/build_embedder.dart',
      '--mode=release',
    ]);
  }

  final bundleDir = p.join(root, 'build', 'embedder', 'release', 'bundle');
  _validateBundle(bundleDir);

  final outDir = Directory(p.join(root, 'build', 'release'));
  await outDir.create(recursive: true);
  final archivePath = p.join(outDir.path, _archiveName);
  final checksumPath = p.join(outDir.path, _checksumName);

  final stageDir = await Directory.systemTemp.createTemp(
    'switch-launcher-release-',
  );
  try {
    stdout.writeln('==> Staging bundle…');
    await _runInherit('cp', ['-a', p.join(bundleDir, '.'), stageDir.path]);

    final daemonBin = File(
      p.join(root, 'build', 'daemon', 'release', 'switch-launcherd'),
    );
    if (daemonBin.existsSync()) {
      stdout.writeln('==> Including build/daemon/release/switch-launcherd…');
      final binDir = Directory(p.join(stageDir.path, 'bin'));
      await binDir.create(recursive: true);
      await _runInherit('cp', [
        '-p',
        daemonBin.path,
        p.join(binDir.path, 'switch-launcherd'),
      ]);
    }

    stdout.writeln('==> Creating $_archiveName…');
    await _runInherit('tar', ['-czf', archivePath, '-C', stageDir.path, '.']);
  } finally {
    try {
      if (stageDir.existsSync()) await stageDir.delete(recursive: true);
    } on FileSystemException {
      // Best-effort cleanup.
    }
  }

  stdout.writeln('==> Computing SHA-256 checksum…');
  final digest = await sha256.bind(File(archivePath).openRead()).first;
  final hex = digest.toString().toLowerCase();
  await File(checksumPath).writeAsString('$hex  $_archiveName\n', flush: true);

  stdout.writeln('==> Archive:  $archivePath');
  stdout.writeln('==> Checksum: $checksumPath ($hex)');

  final ghArgs = <String>[
    'release',
    'create',
    tag,
    archivePath,
    checksumPath,
    '--repo',
    options.repo,
    '--title',
    tag,
    '--generate-notes',
  ];

  if (options.dryRun) {
    stdout.writeln('==> Dry run: skipping gh ${ghArgs.join(' ')}');
    return;
  }

  stdout.writeln('==> Publishing GitHub Release $tag…');
  await _runInherit('gh', ghArgs);
  stdout.writeln('==> Published $tag to ${options.repo}');
}

_PublishOptions _parseArgs(List<String> args) {
  var skipBuild = false;
  var dryRun = false;
  var repo = _defaultRepo;
  var showHelp = false;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--skip-build') {
      skipBuild = true;
    } else if (arg == '--dry-run') {
      dryRun = true;
    } else if (arg == '-h' || arg == '--help') {
      showHelp = true;
    } else if (arg == '--repo') {
      if (i + 1 >= args.length) {
        throw const FormatException('--repo requires <owner/name>');
      }
      repo = args[++i];
    } else if (arg.startsWith('--repo=')) {
      repo = arg.substring('--repo='.length);
    } else {
      throw FormatException('Unknown option: $arg');
    }
  }

  if (repo.isEmpty ||
      !RegExp(r'^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$').hasMatch(repo)) {
    throw FormatException('Invalid --repo value: $repo (expected owner/name)');
  }

  return _PublishOptions(
    skipBuild: skipBuild,
    dryRun: dryRun,
    repo: repo,
    showHelp: showHelp,
  );
}

String _readAndVerifyVersion(String root) {
  final pubspecFile = File(p.join(root, 'pubspec.yaml'));
  final appVersionFile = File(
    p.join(root, 'lib', 'src', 'app', 'app_version.dart'),
  );
  if (!pubspecFile.existsSync()) {
    throw StateError('Missing pubspec.yaml in $root');
  }
  if (!appVersionFile.existsSync()) {
    throw StateError('Missing lib/src/app/app_version.dart in $root');
  }

  final pubspec = pubspecFile.readAsStringSync();
  final pubspecVersion = RegExp(
    r'^version:\s*([^\s+]+)',
    multiLine: true,
  ).firstMatch(pubspec)?.group(1);
  if (pubspecVersion == null || pubspecVersion.isEmpty) {
    throw StateError('Could not parse version: from pubspec.yaml');
  }

  final appVersionSource = appVersionFile.readAsStringSync();
  final dartVersion = RegExp(
    r"const\s+kAppVersion\s*=\s*'([^']+)'",
  ).firstMatch(appVersionSource)?.group(1);
  if (dartVersion == null || dartVersion.isEmpty) {
    throw StateError(
      'Could not parse kAppVersion from lib/src/app/app_version.dart',
    );
  }

  if (pubspecVersion != dartVersion) {
    throw StateError(
      'Version mismatch: pubspec.yaml has "$pubspecVersion" '
      'but kAppVersion is "$dartVersion".',
    );
  }
  return pubspecVersion;
}

void _validateBundle(String bundleDir) {
  if (!Directory(bundleDir).existsSync()) {
    throw StateError('Missing bundle directory: $bundleDir');
  }
  for (final entry in _requiredBundleEntries) {
    final fullPath = p.join(bundleDir, entry);
    final type = FileSystemEntity.typeSync(fullPath);
    final valid = entry == 'data/flutter_assets'
        ? type == FileSystemEntityType.directory
        : type == FileSystemEntityType.file;
    if (!valid) {
      throw StateError('Incomplete bundle: missing $fullPath');
    }
  }
}

Future<void> _runInherit(String executable, List<String> arguments) async {
  final process = await Process.start(
    executable,
    arguments,
    mode: ProcessStartMode.inheritStdio,
  );
  final code = await process.exitCode;
  if (code != 0) {
    throw ProcessException(
      executable,
      arguments,
      'Exited with code $code',
      code,
    );
  }
}
