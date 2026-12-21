import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/linux/linux_process.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/linux/steam_game_launcher.dart';

/// Records signals sent to single pids; every pid is alive until killed.
class _Signals implements PosixSignals {
  final sent = <(int, int)>[];
  final dead = <int>{};

  @override
  bool sendToPid(int pid, int sig) {
    sent.add((pid, sig));
    if (sig == Signals.sigkill || sig == Signals.sigterm) dead.add(pid);
    return true;
  }

  @override
  bool pidAlive(int pid) => !dead.contains(pid);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}: groups are not used');
}

void main() {
  late Directory proc;
  late _Signals signals;
  final started = <List<String>>[];

  void process(int pid, int parent, List<String> argv) {
    final dir = Directory('${proc.path}/$pid')..createSync();
    File('${dir.path}/stat').writeAsStringSync(
      '$pid (x) S $parent 1 1 0 -1 0 0 0 0 0 0 0 0 0 20 0 1 0 ${1000 + pid} 0',
    );
    File(
      '${dir.path}/cmdline',
    ).writeAsStringSync('${argv.join('\u0000')}\u0000');
  }

  void environ(int pid, Map<String, String> env) =>
      File('${proc.path}/$pid/environ').writeAsStringSync(
        env.entries.map((e) => '${e.key}=${e.value}\u0000').join(),
      );

  LinuxProcess launcher({Duration timeout = const Duration(seconds: 1)}) =>
      LinuxProcess(
        environment: const {'DISPLAY': ':2'},
        signals: signals,
        proc: ProcFs(root: proc.path),
        startDetached: (executable, arguments, cwd) async =>
            started.add([executable, ...arguments]),
        steamStartTimeout: timeout,
        pollInterval: const Duration(milliseconds: 5),
        // The pids are made up: the kernel must not be asked about them.
        waitExit: (_) async => false,
      );

  const game = CatalogApplicationAdapter(
    namespace: 'steam',
    sourceId: '2868840',
    title: 'Slay the Spire 2',
    launchSpec: ApplicationLaunchSpec(
      executable: 'steam',
      arguments: ['-silent', 'steam://rungameid/2868840'],
      steamAppId: 2868840,
    ),
  );

  setUp(() {
    proc = Directory.systemTemp.createTempSync('proc');
    signals = _Signals();
    started.clear();
    // The Steam client (group 500) and an unrelated reaper.
    process(500, 1, ['/home/u/.local/share/Steam/ubuntu12_32/steam']);
    environ(500, {'DISPLAY': ':2'});
    process(510, 500, ['/x/reaper', 'SteamLaunch', 'AppId=99', '--', 'other']);
  });
  tearDown(() => proc.deleteSync(recursive: true));

  test('hands the URL to Steam and follows the game reaper tree', () async {
    final pending = launcher().launch(game);
    process(600, 500, ['/x/reaper', 'SteamLaunch', 'AppId=2868840', '--', 'g']);
    process(601, 600, ['/x/game']);
    process(602, 601, ['/x/game-helper']);

    final launch = await pending;
    expect(started.single, ['steam', '-silent', 'steam://rungameid/2868840']);
    expect(launch.pid, 600);
    expect(launch.scope, const ProcessScope.tree(600));
    expect(launch.startTimeTicks, 1600);
  });

  test('window pids add the pid seen inside a sandbox (Flatpak)', () {
    process(700, 500, ['/usr/bin/bwrap']);
    process(701, 700, ['/app/bin/app']);
    File(
      '${proc.path}/700/status',
    ).writeAsStringSync('Name:\tbwrap\nNSpid:\t700\n');
    File(
      '${proc.path}/701/status',
    ).writeAsStringSync('Name:\tapp\nNSpid:\t701\t2\nPPid:\t700\n');

    expect(launcher().windowPids(const ProcessScope.tree(700)), {700, 701, 2});
  });

  test('pausing and closing the game never signal the Steam client', () async {
    process(600, 500, ['/x/reaper', 'SteamLaunch', 'AppId=2868840', '--', 'g']);
    process(601, 600, ['/x/game']);
    final launcher_ = launcher();

    const scope = ProcessScope.tree(600);
    expect(launcher_.windowPids(scope), {600, 601});
    expect(launcher_.pause(scope), isTrue);
    await launcher_.terminate(scope, Duration.zero);

    final targets = signals.sent.map((s) => s.$1).toSet();
    expect(targets, {600, 601});
    expect(signals.sent, contains((601, Signals.sigstop)));
    expect(signals.sent, contains((601, Signals.sigterm)));
    expect(launcher_.isAlive(scope), isFalse);
  });

  test('a game Steam never starts fails with a typed error', () async {
    await expectLater(
      launcher(timeout: const Duration(milliseconds: 30)).launch(game),
      throwsA(isA<ProcessLaunchException>()),
    );
  });
  test('isCancelled stops the wait without reaching the timeout', () async {
    var polls = 0;
    final watch = Stopwatch()..start();
    await expectLater(
      launcher(
        timeout: const Duration(seconds: 30),
      ).launch(game, isCancelled: () => ++polls > 2),
      throwsA(isA<ProcessLaunchCancelledException>()),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('refuses while Steam runs on another display (KDE)', () async {
    environ(500, {'DISPLAY': ':0'});
    await expectLater(
      launcher().launch(game),
      throwsA(
        isA<ProcessLaunchException>().having(
          (e) => e.message,
          'message',
          SteamGameLauncher.elsewhereMessage,
        ),
      ),
    );
    expect(started, isEmpty);
  });
}
