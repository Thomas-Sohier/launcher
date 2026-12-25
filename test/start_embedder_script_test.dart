// The session supervisor (deploy/bundle/start-embedder.sh) and the session
// runner it starts, with fake launchers and fake system tools.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import 'support/fake_bundle.dart';

const _kInterceptModeArgs =
    '--system set-property org.shadowblip.InputPlumber '
    '/org/shadowblip/InputPlumber/CompositeDevice0 '
    'org.shadowblip.Input.CompositeDevice InterceptMode u 1';

const _kSwitchToDesktopArgs =
    '--user call com.steampowered.SteamOSManager1 '
    '/com/steampowered/SteamOSManager1 '
    'com.steampowered.SteamOSManager1.SessionManagement1 SwitchToDesktopMode';

final class _Harness {
  _Harness._(this.root);

  final Directory root;

  String get _path => root.path;
  String get install => p.join(_path, 'install');
  String get state => p.join(_path, 'state');
  String version(String id) => p.join(install, 'versions', id);

  File get pending => File(p.join(state, 'update_pending'));
  File get failures => File(p.join(state, 'boot_failures'));
  File get bootOk => File(p.join(state, 'boot_ok'));
  File get rolledBack => File(p.join(state, 'update_rolled_back'));
  File get runs => File(p.join(_path, 'runs.log'));
  File get busctl => File(p.join(_path, 'busctl.log'));
  File get gamescopectl => File(p.join(_path, 'gamescopectl.log'));

  static Future<_Harness> create() async {
    final harness = _Harness._(
      await Directory.systemTemp.createTemp('start_embedder_test_'),
    );
    await Directory(harness.state).create();
    await Directory(p.join(harness._path, 'runtime')).create();
    for (final (tool, log) in [
      ('busctl', harness.busctl),
      ('gamescopectl', harness.gamescopectl),
    ]) {
      await writeExecutable(
        p.join(harness._path, 'bin', tool),
        '#!/usr/bin/env bash\nprintf \'%s\\n\' "\$*" >> "${log.path}"\n',
      );
    }
    await writeExecutable(
      p.join(harness.install, 'start-embedder.sh'),
      repoFile('deploy/bundle/start-embedder.sh'),
    );
    return harness;
  }

  /// A version whose launcher logs [name] and its arguments, then runs [body].
  Future<void> writeVersion(String name, String body) => writeFakeBundle(
    version(name),
    embedder: 'echo "$name \$*" >> "${runs.path}"\n$body',
  );

  Future<void> link(String name, String id) =>
      Link(p.join(install, name)).create('versions/$id');

  /// `new` current and pending, `old` previous.
  Future<void> updated(String newBody, {String oldBody = 'exit 0'}) async {
    await writeVersion('new', newBody);
    await writeVersion('old', oldBody);
    await link('current', 'new');
    await link('previous', 'old');
    await pending.writeAsString('0.2.0\n');
  }

  Map<String, String> environment({
    String backend = 'gamescope',
    int minHealthy = 10,
    int watchdog = 60,
  }) => {
    'HOME': _path,
    'PATH':
        '${p.join(_path, 'bin')}:'
        '${Platform.environment['PATH'] ?? '/usr/bin:/bin'}',
    'XDG_RUNTIME_DIR': p.join(_path, 'runtime'),
    'SWITCH_LAUNCHER_STATE_DIR': state,
    'SWITCH_LAUNCHER_BACKEND': backend,
    'SWITCH_LAUNCHER_MIN_HEALTHY_SECONDS': '$minHealthy',
    'SWITCH_LAUNCHER_WATCHDOG_SECONDS': '$watchdog',
    'SWITCH_LAUNCHER_STOP_SECONDS': '1',
    'SWITCH_LAUNCHER_SUPERVISOR_STOP_SECONDS': '5',
  };

  Future<ProcessResult> run({
    String backend = 'gamescope',
    int minHealthy = 10,
    int watchdog = 60,
  }) => Process.run(
    'bash',
    [p.join(install, 'start-embedder.sh')],
    environment: environment(
      backend: backend,
      minHealthy: minHealthy,
      watchdog: watchdog,
    ),
  );

  List<String> lines(File file) => file.existsSync()
      ? file.readAsLinesSync().where((line) => line.isNotEmpty).toList()
      : const [];

  List<String> get launched => [
    for (final line in lines(runs)) line.split(' ').first,
  ];

  String get current => Link(p.join(install, 'current')).targetSync();
}

void main() {
  group(
    'deploy/bundle/start-embedder.sh',
    skip: Platform.isLinux ? false : 'Linux-only shell script',
    () {
      late _Harness h;

      setUp(() async => h = await _Harness.create());
      tearDown(() async => h.root.delete(recursive: true));

      void expectRolledBack(ProcessResult result) {
        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect('${result.stderr}', contains('rolled back'));
        expect(h.current, 'versions/old');
        expect(h.launched.last, 'old');
        expect(h.rolledBack.readAsStringSync().trim(), '0.2.0');
        expect(h.pending.existsSync(), isFalse);
        expect(h.failures.existsSync(), isFalse);
        expect(Link(p.join(h.install, 'previous')).existsSync(), isFalse);
        expect(h.lines(h.busctl), isNot(contains(_kSwitchToDesktopArgs)));
      }

      test('a normal exit restores the hardware and changes nothing', () async {
        await h.updated('exit 0');
        await h.failures.writeAsString('1\n');

        final result = await h.run();

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(h.lines(h.runs), ['new --backend gamescope']);
        expect(h.current, 'versions/new');
        expect(h.failures.existsSync(), isFalse);
        expect(h.lines(h.busctl), contains(_kInterceptModeArgs));
        expect(
          h.lines(h.gamescopectl),
          containsAll([
            'drm_sleep_internal_screen 0',
            'drm_sleep_external_screen 0',
          ]),
        );
      });

      test('two crashes of an update roll back and relaunch', () async {
        await h.updated('exit 1');

        final first = await h.run();
        expect(first.exitCode, 1);
        expect(h.failures.readAsStringSync().trim(), '1');
        expect(h.current, 'versions/new');

        expectRolledBack(await h.run());
        expect(h.launched, ['new', 'new', 'old']);
      });

      test(
        'a crash long after the start still counts while unconfirmed',
        () async {
          await h.updated('sleep 2\nexit 1');
          await h.run(minHealthy: 1);
          expect(h.failures.readAsStringSync().trim(), '1');
          expectRolledBack(await h.run(minHealthy: 1));
        },
      );

      test('a hung update is killed and rolled back at once', () async {
        await h.updated('trap "" TERM\nsleep 30');

        expectRolledBack(await h.run(watchdog: 1));
        expect(h.launched, ['new', 'old']);
      });

      test('a confirmed boot stops the watchdog', () async {
        await h.updated('echo now > "${h.bootOk.path}"\nsleep 2\nexit 0');

        final result = await h.run(watchdog: 1);

        expect(result.exitCode, 0, reason: '${result.stderr}');
        expect(h.current, 'versions/new');
      });

      test('a broken run-session.sh rolls back', () async {
        await h.updated('exit 0');
        await writeExecutable(
          p.join(h.version('new'), 'run-session.sh'),
          '#!/usr/bin/env bash\nif then\n',
        );

        await h.run();
        expect(h.lines(h.gamescopectl), isNotEmpty);
        expectRolledBack(await h.run());
      });

      test('a missing version rolls back', () async {
        await h.updated('exit 0');
        await Directory(h.version('new')).delete(recursive: true);

        await h.run();
        expectRolledBack(await h.run());
      });

      test('no rollback to a missing or incomplete version', () async {
        await h.updated('exit 1');
        await File(p.join(h.version('old'), 'lib', 'libapp.so')).delete();

        await h.run();
        final second = await h.run();

        expect(second.exitCode, 1);
        expect(h.current, 'versions/new');
        expect(h.launched, ['new', 'new']);

        await Link(p.join(h.install, 'previous')).delete();
        await h.run();
        expect(h.current, 'versions/new');
        expect(h.lines(h.busctl), contains(_kSwitchToDesktopArgs));
      });

      test('a clean exit of an unconfirmed update is not a failure', () async {
        await h.updated('exit 143');

        final first = await h.run();
        final second = await h.run();

        expect([first.exitCode, second.exitCode], [143, 143]);
        expect(h.failures.existsSync(), isFalse);
        expect(h.pending.existsSync(), isTrue);
        expect(h.current, 'versions/new');
      });

      test('a crash after a fresh boot_ok is not a boot failure', () async {
        await h.bootOk.writeAsString('2026-01-01T00:00:00Z\n');
        await h.updated('echo later > "${h.bootOk.path}"\nexit 1');

        final result = await h.run();

        expect(result.exitCode, 1);
        expect(h.failures.existsSync(), isFalse);
        expect(h.current, 'versions/new');
      });

      test('outside an update, a late crash is not counted', () async {
        await h.writeVersion('new', 'sleep 2\nexit 1');
        await h.link('current', 'new');

        await h.run(minHealthy: 1);

        expect(h.failures.existsSync(), isFalse);
      });

      test('three fast crashes fall back to the desktop', () async {
        await h.writeVersion('new', 'exit 1');
        await h.link('current', 'new');

        await h.run();
        await h.run();
        expect(h.lines(h.busctl), isNot(contains(_kSwitchToDesktopArgs)));
        final third = await h.run();

        expect(third.exitCode, 1);
        expect(h.failures.existsSync(), isFalse);
        expect(h.lines(h.busctl), contains(_kSwitchToDesktopArgs));
      });

      test('wayland: no gamescope tool, daemon nor desktop fallback', () async {
        await h.writeVersion('new', 'exit 1');
        await h.link('current', 'new');
        final daemon = File(p.join(h.root.path, 'daemon.log'));
        await writeExecutable(
          p.join(h.version('new'), 'bin', 'switch-launcherd'),
          '#!/usr/bin/env bash\necho "\$*" >> "${daemon.path}"\n',
        );

        for (var i = 0; i < 3; i++) {
          await h.run(backend: 'wayland');
        }

        expect(h.lines(h.runs).first, 'new --backend wayland');
        expect(daemon.existsSync(), isFalse);
        expect(h.gamescopectl.existsSync(), isFalse);
        expect(h.lines(h.busctl), isNot(contains(_kSwitchToDesktopArgs)));

        await h.run();
        expect(h.lines(daemon).single, contains('--compositor none'));
      });

      test('SIGTERM stops the launcher and restores the hardware', () async {
        await h.writeVersion(
          'new',
          'trap "echo stopped >> ${h.runs.path}; exit 0" TERM\n'
              'while true; do sleep 0.05; done',
        );
        await h.link('current', 'new');

        final process = await Process.start('bash', [
          p.join(h.install, 'start-embedder.sh'),
        ], environment: h.environment());
        process.stdout.drain<void>().ignore();
        process.stderr.drain<void>().ignore();
        for (var i = 0; i < 200 && !h.runs.existsSync(); i++) {
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        process.kill();
        await process.exitCode;

        expect(h.lines(h.runs).last, 'stopped');
        expect(h.lines(h.busctl), contains(_kInterceptModeArgs));
        expect(h.failures.existsSync(), isFalse);
      });
    },
  );
}
