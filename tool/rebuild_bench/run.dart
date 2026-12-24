// Counts widget rebuilds in the real application, action by action.
//
//   dart run tool/rebuild_bench/run.dart [--no-build] [home|pages|app ...]
//
// Builds the debug embedder bundle around `app.dart`, then plays each part of
// the scenario in its own headless Sway: private HOME and runtime directory,
// fake applications (`foot` windows), simulated pad, no sound. Linux only;
// needs sway, foot and the native build tools (docs/guide-developpeur.md § 4).

import 'dart:convert';
import 'dart:io';

const _parts = ['home', 'pages', 'app'];
const _bundle = 'build/embedder/debug/bundle/switch_launcher_embedder';
const _timeout = Duration(seconds: 100);

Future<void> main(List<String> arguments) async {
  final build = !arguments.contains('--no-build');
  final asked = arguments.where((a) => a != '--no-build').toList();
  if (!Platform.isLinux || asked.any((a) => !_parts.contains(a))) {
    stderr.writeln(
      'Usage (Linux): dart run tool/rebuild_bench/run.dart '
      '[--no-build] [${_parts.join('|')} ...]',
    );
    exitCode = 64;
    return;
  }
  if (build && !await _build()) {
    exitCode = 1;
    return;
  }
  final root = Directory.systemTemp.createTempSync('rebuild-bench-');
  try {
    final widgets = _writeWidgetNames(root);
    // Separate compositors, so the parts do not disturb each other.
    final reports = await Future.wait([
      for (final part in asked.isEmpty ? _parts : asked)
        _play(part, Directory('${root.path}/$part')..createSync(), widgets),
    ]);
    reports.forEach(stdout.writeln);
    if (reports.any((report) => report.startsWith('FAILED'))) exitCode = 1;
  } finally {
    root.deleteSync(recursive: true);
  }
}

Future<bool> _build() async {
  // Debug: the rebuild hook the counter uses does not exist in the AOT modes.
  final process = await Process.start(Platform.resolvedExecutable, const [
    'run',
    'tool/build_embedder.dart',
    '--mode=debug',
    '--target=tool/rebuild_bench/app.dart',
  ], mode: ProcessStartMode.inheritStdio);
  return await process.exitCode == 0;
}

/// Names of the widgets this repository declares: the others belong to
/// Flutter or to a dependency.
File _writeWidgetNames(Directory root) {
  final declaration = RegExp(
    r'class (\w+)(?:<[^{]*?>)?\s+extends\s+(?:\w*Widget|InheritedModel)\b',
  );
  final names = {
    for (final folder in ['lib', 'packages/launcher_ui/lib'])
      for (final file in Directory(folder).listSync(recursive: true))
        if (file is File && file.path.endsWith('.dart'))
          for (final match in declaration.allMatches(file.readAsStringSync()))
            match[1]!,
  };
  return File('${root.path}/widgets')..writeAsStringSync(names.join('\n'));
}

Future<String> _play(String part, Directory directory, File widgets) async {
  final home = '${directory.path}/home';
  final runtime = Directory('${directory.path}/run')..createSync();
  Process.runSync('chmod', ['700', runtime.path]);
  _writeConfig(Directory('$home/.config/switch-launcher'));
  final result = File('${directory.path}/result.json');
  final log = File('${directory.path}/log').openWrite();
  final environment = {
    'PATH': '/usr/bin:/bin',
    // Always there; foot refuses to start without a UTF-8 locale.
    'LANG': 'C.UTF-8',
    'HOME': home,
    'XDG_RUNTIME_DIR': runtime.path,
    // No bus: nothing here reaches the desktop in use, and the Bluetooth
    // devices around do not change the figures.
    'DBUS_SESSION_BUS_ADDRESS': 'unix:path=${runtime.path}/none',
    'DBUS_SYSTEM_BUS_ADDRESS': 'unix:path=${runtime.path}/none',
  };
  Future<Process> start(
    String command,
    List<String> arguments,
    Map<String, String> extra,
  ) async {
    final process = await Process.start(
      command,
      arguments,
      environment: {...environment, ...extra},
      includeParentEnvironment: false,
    );
    process.stdout.listen(log.add);
    process.stderr.listen(log.add);
    return process;
  }

  final sway = await start(
    'sway',
    ['-c', File('tool/headless_sway.conf').absolute.path],
    const {
      'WLR_BACKENDS': 'headless',
      // The software renderer is too slow: actions would overlap.
      'WLR_RENDERER': 'gles2',
      'WLR_LIBINPUT_NO_DEVICES': '1',
    },
  );
  try {
    final sockets = await _sockets(runtime);
    if (sockets == null) return 'FAILED $part: Sway did not start';
    final app = await start(
      File(_bundle).absolute.path,
      const ['--backend', 'wayland'],
      {
        'SWAYSOCK': sockets.ipc,
        'WAYLAND_DISPLAY': sockets.wayland,
        'BENCH_PART': part,
        'BENCH_WIDGETS': widgets.path,
        'BENCH_RESULT': result.path,
      },
    );
    final code = await app.exitCode.timeout(
      _timeout,
      onTimeout: () {
        app.kill(ProcessSignal.sigkill);
        return -1;
      },
    );
    if (code != 0 || !result.existsSync()) {
      await log.flush();
      final lines = File('${directory.path}/log').readAsLinesSync();
      final last = lines.skip(lines.length > 20 ? lines.length - 20 : 0);
      return 'FAILED $part (exit $code)\n${last.join('\n')}';
    }
    return _report(
      part,
      jsonDecode(result.readAsStringSync()) as List<Object?>,
    );
  } finally {
    sway.kill();
    await sway.exitCode;
    await log.close();
  }
}

Future<({String ipc, String wayland})?> _sockets(Directory runtime) async {
  final display = RegExp(r'^wayland-\d+$');
  for (var attempt = 0; attempt < 50; attempt++) {
    final names = [
      for (final entry in runtime.listSync()) entry.uri.pathSegments.last,
    ];
    final ipc = names.where((n) => n.startsWith('sway-ipc.')).firstOrNull;
    final wayland = names.where(display.hasMatch).firstOrNull;
    if (ipc != null && wayland != null) {
      return (ipc: '${runtime.path}/$ipc', wayland: wayland);
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return null;
}

void _writeConfig(Directory directory) {
  directory.createSync(recursive: true);
  for (final name in ['landscape.png', 'portrait.png']) {
    File('test/fixtures/launch/$name').copySync('${directory.path}/$name');
  }
  final config = StringBuffer('''
[settings]
user_name = "Bench"
language = "en"
show_date = true
sound_effects = false
favorite_entries = ["local:app1", "local:app3"]
home_filters = true
''');
  // With its filters and several sections, the home opens on all of them, not
  // on the favourites.
  const sections = {1: 'Games', 19: 'Media', 25: 'Tools'};
  for (var i = 1; i <= 28; i++) {
    if (sections[i] case final name?) {
      config.write('\n[[menu]]\nname = "$name"\n');
    }
    config.write('''

[[menu.entry]]
id = "app$i"
title = "Fake app $i"
${i.isOdd ? 'icon = "${i % 3 == 0 ? 'landscape' : 'portrait'}.png"' : ''}
exec = "/usr/bin/foot"
args = ["--app-id=rebuild-bench-$i", "sleep", "600"]
fullscreen = true
profile = "pausable"
guide_action = "pause_menu"
''');
  }
  File('${directory.path}/config.toml').writeAsStringSync('$config');
}

String _report(String part, List<Object?> steps) {
  final report = StringBuffer('\n===== $part');
  for (final step in steps.cast<Map<String, Object?>>()) {
    report.write(
      '\n${step['step']}: ${step['rebuilds']} rebuilds, '
      '${step['unchanged']} unchanged, ${step['frames']} frames '
      '[${step['state']}]',
    );
    for (final cause
        in (step['causes']! as List).cast<Map<String, Object?>>()) {
      report.write('\n    ${cause['widget']}: ${cause['below']}');
    }
  }
  return '$report';
}
