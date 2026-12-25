import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/features/update/models/bundle_layout.dart';

import 'fetch_flutter_engine.dart';

const _usage = '''
Builds the native EGL (Wayland or X11) embedder bundle.

Steps:
  1. Fetch/cache flutter_embedder.h + libflutter_engine.so via
     tool/fetch_flutter_engine.dart (unless --engine-dir is passed).
  2. Run `flutter build bundle` (debug) or `flutter assemble` (profile/release)
     to produce flutter_assets (and lib/libapp.so for AOT modes).
  3. Configure and build native/embedder (and, for profile and release,
     native/daemon) with CMake + Ninja.
  4. Assemble a relocatable bundle in build/embedder/<mode>/bundle/, with its
     install.sh.

Usage: dart run tool/build_embedder.dart [options]

  --mode <debug|profile|release>  build mode (default: release)
  --target <path>                 Dart entrypoint (default: lib/main.dart)
  --flutter-root <path>           override FLUTTER_ROOT
  --engine-dir <path>             use an existing dir containing
                                  flutter_embedder.h and libflutter_engine.so
  --no-download                   do not download engine artifacts
  --skip-flutter                  skip flutter bundle/assemble step
  --dry-run                       print commands without executing them
  -h, --help                      show this help''';

final class _BuildOptions {
  const _BuildOptions({
    required this.mode,
    required this.target,
    this.flutterRootOverride,
    this.engineDirOverride,
    this.noDownload = false,
    this.skipFlutter = false,
    this.dryRun = false,
    this.showHelp = false,
  });

  final EngineMode mode;
  final String target;
  final String? flutterRootOverride;
  final String? engineDirOverride;
  final bool noDownload;
  final bool skipFlutter;
  final bool dryRun;
  final bool showHelp;
}

Future<void> main(List<String> arguments) async {
  final _BuildOptions options;
  try {
    options = _parseArgs(arguments);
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

  final projectRoot = Directory.current.path;
  final modeName = options.mode.name;
  final buildRoot = p.join(projectRoot, 'build', 'embedder', modeName);
  final flutterOutDir = p.join(buildRoot, 'flutter');
  final cmakeBuildDir = p.join(buildRoot, 'cmake');
  final bundleDir = p.join(buildRoot, 'bundle');

  final flutterRoot = resolveFlutterRoot(
    overridePath: options.flutterRootOverride,
    environment: Platform.environment,
  );
  final flutterExecutable = _flutterExecutable(flutterRoot);

  // 1. Resolve or fetch the Flutter embedder engine.
  final String engineDir;
  if (options.engineDirOverride != null) {
    engineDir = p.normalize(options.engineDirOverride!);
  } else {
    try {
      final fetched = await fetchEngine(
        options: FetchEngineOptions(
          modes: <EngineMode>[options.mode],
          outputRoot: p.join(projectRoot, 'build', 'flutter_engine'),
          flutterRootOverride: options.flutterRootOverride,
          noDownload: options.noDownload,
          dryRun: options.dryRun,
          pinsPath: p.join(projectRoot, kEnginePinsPath),
        ),
        environment: Platform.environment,
      );
      engineDir = fetched.single.destinationDir;
      if (options.dryRun) {
        stdout.writeln('[dry-run] engine dir: $engineDir');
      }
    } on FetchEngineException catch (error) {
      stderr.writeln('Error: ${error.message}');
      exitCode = 1;
      return;
    }
  }

  // 2. Build Flutter assets (and AOT libapp.so for profile/release).
  if (!options.skipFlutter) {
    final flutterArgs = _flutterBuildArgs(
      mode: options.mode,
      target: options.target,
      outputDir: flutterOutDir,
    );
    final ok = await _runCommand(
      flutterExecutable,
      flutterArgs,
      dryRun: options.dryRun,
    );
    if (!options.dryRun) _removeGtkArtifacts(projectRoot);
    if (!ok) {
      exitCode = 1;
      return;
    }
  }

  // 3. Configure and build native/embedder with CMake + Ninja.
  final cmakeBuildType = _cmakeBuildType(options.mode);
  final cmakeConfigureArgs = <String>[
    '-S',
    p.join(projectRoot, 'native', 'embedder'),
    '-B',
    cmakeBuildDir,
    '-G',
    'Ninja',
    '-DCMAKE_BUILD_TYPE=$cmakeBuildType',
    '-DFLUTTER_ENGINE_DIR=$engineDir',
  ];
  if (!await _runCommand('cmake', cmakeConfigureArgs, dryRun: options.dryRun)) {
    exitCode = 1;
    return;
  }
  if (!await _runCommand('cmake', <String>[
    '--build',
    cmakeBuildDir,
  ], dryRun: options.dryRun)) {
    exitCode = 1;
    return;
  }

  final daemonBuildDir = p.join(projectRoot, 'build', 'daemon', 'release');
  if (options.mode != EngineMode.debug) {
    final ok =
        await _runCommand('cmake', <String>[
          '-S',
          p.join(projectRoot, 'native', 'daemon'),
          '-B',
          daemonBuildDir,
          '-G',
          'Ninja',
          '-DCMAKE_BUILD_TYPE=Release',
          '-DSWITCH_DAEMON_REQUIRE_OSD=ON',
        ], dryRun: options.dryRun) &&
        await _runCommand('cmake', <String>[
          '--build',
          daemonBuildDir,
          '--target',
          'switch-launcherd',
          'switch-launcher-legion-battery',
        ], dryRun: options.dryRun);
    if (!ok) {
      exitCode = 1;
      return;
    }
  }

  // 4. Assemble relocatable bundle.
  final icuSource = _resolveIcuDataFile(flutterRoot);
  if (options.dryRun) {
    stdout.writeln('[dry-run] assemble bundle into $bundleDir');
    stdout.writeln('  binary:  switch_launcher_embedder');
    stdout.writeln('  scripts: install.sh, run-session.sh, share/');
    stdout.writeln('  lib:     libflutter_engine.so');
    if (options.mode != EngineMode.debug) {
      stdout.writeln('  lib:     libapp.so');
    }
    stdout.writeln('  data:    flutter_assets/');
    stdout.writeln('  data:    icudtl.dat (from ${icuSource ?? '<missing>'})');
    return;
  }

  if (icuSource == null) {
    stderr.writeln('Error: Could not find icudtl.dat in the Flutter cache.');
    exitCode = 1;
    return;
  }

  await _assembleBundle(
    projectRoot: projectRoot,
    bundleDir: bundleDir,
    cmakeBuildDir: cmakeBuildDir,
    engineDir: engineDir,
    flutterOutDir: flutterOutDir,
    icuSource: icuSource,
    mode: options.mode,
    daemonBuildDir: daemonBuildDir,
  );
  stdout.writeln('Bundle ready: $bundleDir');
}

_BuildOptions _parseArgs(List<String> arguments) {
  var mode = EngineMode.release;
  var target = p.join('lib', 'main.dart');
  String? flutterRootOverride;
  String? engineDirOverride;
  var noDownload = false;
  var skipFlutter = false;
  var dryRun = false;
  var showHelp = false;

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
    } else if (arg == '--no-download') {
      noDownload = true;
    } else if (arg == '--skip-flutter') {
      skipFlutter = true;
    } else if (arg == '--dry-run') {
      dryRun = true;
    } else if (arg == '--mode' || arg.startsWith('--mode=')) {
      final value = arg.contains('=')
          ? arg.substring('--mode='.length)
          : requireValue(i++, '--mode');
      final parsed = EngineMode.parse(value);
      if (parsed == null) {
        throw FormatException(
          'Invalid mode "$value". Expected debug, profile, or release.',
        );
      }
      mode = parsed;
    } else if (arg == '--target' || arg.startsWith('--target=')) {
      target = arg.contains('=')
          ? arg.substring('--target='.length)
          : requireValue(i++, '--target');
    } else if (arg == '--flutter-root' || arg.startsWith('--flutter-root=')) {
      flutterRootOverride = arg.contains('=')
          ? arg.substring('--flutter-root='.length)
          : requireValue(i++, '--flutter-root');
    } else if (arg == '--engine-dir' || arg.startsWith('--engine-dir=')) {
      engineDirOverride = arg.contains('=')
          ? arg.substring('--engine-dir='.length)
          : requireValue(i++, '--engine-dir');
    } else {
      throw FormatException('Unknown option: $arg');
    }
  }

  return _BuildOptions(
    mode: mode,
    target: target,
    flutterRootOverride: flutterRootOverride,
    engineDirOverride: engineDirOverride,
    noDownload: noDownload,
    skipFlutter: skipFlutter,
    dryRun: dryRun,
    showHelp: showHelp,
  );
}

String _flutterExecutable(String? flutterRoot) {
  if (flutterRoot != null) {
    final candidate = p.join(
      flutterRoot,
      'bin',
      Platform.isWindows ? 'flutter.bat' : 'flutter',
    );
    if (File(candidate).existsSync()) return candidate;
  }
  return Platform.isWindows ? 'flutter.bat' : 'flutter';
}

List<String> _flutterBuildArgs({
  required EngineMode mode,
  required String target,
  required String outputDir,
}) {
  if (mode == EngineMode.debug) {
    return <String>[
      'build',
      'bundle',
      '--target=$target',
      '--asset-dir=${p.join(outputDir, 'flutter_assets')}',
    ];
  }
  return <String>[
    'assemble',
    '--no-version-check',
    '--output=$outputDir',
    '-dTargetPlatform=linux-x64',
    '-dBuildMode=${mode.name}',
    '-dTargetFile=$target',
    '-dTreeShakeIcons=true',
    '${mode.name}_bundle_linux-x64_assets',
  ];
}

String _cmakeBuildType(EngineMode mode) {
  return switch (mode) {
    EngineMode.debug => 'Debug',
    EngineMode.profile => 'Profile',
    EngineMode.release => 'Release',
  };
}

/// `flutter assemble` has no target that builds the AOT library alone: the Linux
/// one also unpacks the GTK embedding into `linux/`, which this project lacks.
void _removeGtkArtifacts(String projectRoot) {
  final ephemeral = Directory(
    p.join(projectRoot, 'linux', 'flutter', 'ephemeral'),
  );
  if (!ephemeral.existsSync()) return;
  ephemeral.deleteSync(recursive: true);
  for (var dir = ephemeral.parent; dir.path != projectRoot; dir = dir.parent) {
    if (dir.listSync().isNotEmpty) return;
    dir.deleteSync();
  }
}

String? _resolveIcuDataFile(String? flutterRoot) {
  if (flutterRoot == null) return null;
  final icu = p.join(
    flutterRoot,
    'bin',
    'cache',
    'artifacts',
    'engine',
    'linux-x64',
    'icudtl.dat',
  );
  return File(icu).existsSync() ? icu : null;
}

Future<bool> _runCommand(
  String executable,
  List<String> arguments, {
  required bool dryRun,
}) async {
  stdout.writeln('+ $executable ${arguments.join(' ')}');
  if (dryRun) return true;
  final process = await Process.start(
    executable,
    arguments,
    mode: ProcessStartMode.inheritStdio,
  );
  return await process.exitCode == 0;
}

Future<void> _assembleBundle({
  required String projectRoot,
  required String bundleDir,
  required String cmakeBuildDir,
  required String engineDir,
  required String flutterOutDir,
  required String icuSource,
  required EngineMode mode,
  required String daemonBuildDir,
}) async {
  final bundle = Directory(bundleDir);
  if (bundle.existsSync()) bundle.deleteSync(recursive: true);

  final libDir = Directory(p.join(bundleDir, 'lib'))
    ..createSync(recursive: true);
  final dataDir = Directory(p.join(bundleDir, 'data'))
    ..createSync(recursive: true);

  // Copy executable.
  final binary = File(p.join(cmakeBuildDir, 'switch_launcher_embedder'));
  if (!binary.existsSync()) {
    throw StateError('Built binary not found at ${binary.path}.');
  }
  final targetBinary = File(p.join(bundleDir, 'switch_launcher_embedder'));
  binary.copySync(targetBinary.path);
  await _makeExecutable(targetBinary.path);

  // Installer, session runner and the files they install.
  for (final (source, target, executable) in _scriptFiles) {
    final file = File(p.join(projectRoot, source));
    if (!file.existsSync()) throw StateError('Missing $source.');
    final copy = File(p.join(bundleDir, target));
    copy.parent.createSync(recursive: true);
    file.copySync(copy.path);
    if (executable) await _makeExecutable(copy.path);
  }
  File(
    p.join(bundleDir, 'VERSION'),
  ).writeAsStringSync('${_pubspecVersion(projectRoot)}\n');

  // Copy libflutter_engine.so.
  final engineLib = File(p.join(engineDir, 'libflutter_engine.so'));
  if (!engineLib.existsSync()) {
    throw StateError('Engine library not found at ${engineLib.path}.');
  }
  final targetEngineLib = File(p.join(libDir.path, 'libflutter_engine.so'));
  engineLib.copySync(targetEngineLib.path);

  // Copy AOT libapp.so for profile/release modes.
  if (mode != EngineMode.debug) {
    final appLib = File(p.join(flutterOutDir, 'lib', 'libapp.so'));
    if (!appLib.existsSync()) {
      throw StateError('AOT library not found at ${appLib.path}.');
    }
    appLib.copySync(p.join(libDir.path, 'libapp.so'));
  }

  // Copy icudtl.dat.
  File(icuSource).copySync(p.join(dataDir.path, 'icudtl.dat'));

  // Copy flutter_assets recursively.
  final assetsSource = Directory(p.join(flutterOutDir, 'flutter_assets'));
  if (!assetsSource.existsSync()) {
    throw StateError(
      'flutter_assets directory not found at ${assetsSource.path}.',
    );
  }
  _copyDirectory(
    assetsSource,
    Directory(p.join(dataDir.path, 'flutter_assets')),
  );

  if (mode == EngineMode.debug) return;
  for (final name in ['switch-launcherd', 'switch-launcher-legion-battery']) {
    final built = File(p.join(daemonBuildDir, name));
    if (!built.existsSync()) {
      throw StateError('Built binary not found at ${built.path}.');
    }
    final target = File(p.join(bundleDir, 'bin', name));
    target.parent.createSync(recursive: true);
    built.copySync(target.path);
    await _makeExecutable(target.path);
  }
  for (final entry in kRequiredBundleEntries) {
    final type = FileSystemEntity.typeSync(p.join(bundleDir, entry.path));
    if (type == FileSystemEntityType.notFound) {
      throw StateError('Incomplete bundle: missing ${entry.path}.');
    }
  }
}

/// (source in the repository, path in the bundle, executable).
const _scriptFiles = <(String, String, bool)>[
  ('deploy/bundle/install.sh', 'install.sh', true),
  ('deploy/bundle/run-session.sh', 'run-session.sh', true),
  ('deploy/bundle/start-embedder.sh', 'share/start-embedder.sh', true),
  ('deploy/bazzite/ogui-steam', 'share/ogui-steam', false),
  (
    'deploy/bazzite/switch-launcher.desktop',
    'share/switch-launcher.desktop',
    false,
  ),
  (
    'deploy/bazzite/switch-launcher-legion-battery.service',
    'share/switch-launcher-legion-battery.service',
    false,
  ),
  (
    'deploy/bazzite/switch-launcher-wifi-reset',
    'share/switch-launcher-wifi-reset',
    true,
  ),
  (
    'deploy/bazzite/switch-launcher-wifi-reset.service',
    'share/switch-launcher-wifi-reset.service',
    false,
  ),
  (
    'deploy/polkit/50-switch-launcher-wifi.rules',
    'share/50-switch-launcher-wifi.rules',
    false,
  ),
  (
    'deploy/systemd/switch-launcher.service',
    'share/switch-launcher.service',
    false,
  ),
  ('deploy/sway/config', 'share/sway/config', false),
  ('config/config.example.toml', 'share/config.example.toml', false),
];

String _pubspecVersion(String projectRoot) {
  final pubspec = File(p.join(projectRoot, 'pubspec.yaml')).readAsStringSync();
  final version = RegExp(
    r'^version:\s*([^\s+]+)',
    multiLine: true,
  ).firstMatch(pubspec)?.group(1);
  if (version == null) throw StateError('No version: in pubspec.yaml.');
  return version;
}

void _copyDirectory(Directory source, Directory destination) {
  destination.createSync(recursive: true);
  for (final entity in source.listSync(recursive: true)) {
    final relative = p.relative(entity.path, from: source.path);
    final targetPath = p.join(destination.path, relative);
    if (entity is Directory) {
      Directory(targetPath).createSync(recursive: true);
    } else if (entity is File) {
      File(targetPath).parent.createSync(recursive: true);
      entity.copySync(targetPath);
    }
  }
}

Future<void> _makeExecutable(String path) async {
  if (Platform.isWindows) return;
  await Process.run('chmod', <String>['+x', path]);
}
