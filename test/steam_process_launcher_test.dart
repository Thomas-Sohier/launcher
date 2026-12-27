import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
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

/// A timer that only fires when the test says so.
class _Timer implements Timer {
  _Timer(this.delay, this.run);

  final Duration delay;
  final void Function() run;
  bool cancelled = false;

  @override
  void cancel() => cancelled = true;

  @override
  bool get isActive => !cancelled;

  @override
  int get tick => 0;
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

  group('Big Picture', () {
    const bigPicture = CatalogApplicationAdapter(
      namespace: 'steam-client',
      sourceId: 'big-picture',
      title: 'Steam',
      launchSpec: ApplicationLaunchSpec(
        executable: 'steam',
        arguments: ['-gamepadui', 'steam://open/bigpicture'],
        steamClient: true,
      ),
    );

    test('reuses the running client and follows all of it', () async {
      // The client hangs from its script, which restarts it after an update.
      process(490, 1, ['bash', '/home/u/.local/share/Steam/steam.sh']);
      process(500, 490, ['/home/u/.local/share/Steam/ubuntu12_32/steam']);

      final launch = await launcher().launch(bigPicture);
      expect(started.single, [
        'steam',
        '-gamepadui',
        'steam://open/bigpicture',
      ]);
      expect(launch.scope, const ProcessScope.tree(490));
      expect(launch.startTimeTicks, 1490);
    });

    test('waits for a client that is starting', () async {
      Directory('${proc.path}/500').deleteSync(recursive: true);
      final pending = launcher().launch(bigPicture);
      await Future<void>.delayed(const Duration(milliseconds: 15));
      process(800, 1, ['/home/u/.local/share/Steam/steamrt64/steam']);
      expect((await pending).pid, 800);
    });

    test('a client that never starts fails with a typed error', () async {
      Directory('${proc.path}/500').deleteSync(recursive: true);
      await expectLater(
        launcher(timeout: const Duration(milliseconds: 30)).launch(bigPicture),
        throwsA(
          isA<ProcessLaunchException>().having(
            (e) => e.reason,
            'reason',
            ProcessLaunchFailure.steamNotStarted,
          ),
        ),
      );
    });

    test('closing asks the client to quit before any signal', () async {
      final linux = launcher();
      final launch = await linux.launch(bigPicture);
      started.clear();

      final closing = linux.terminate(launch.scope, Duration.zero);
      await Future<void>.delayed(const Duration(milliseconds: 15));
      expect(started.single, ['steam', '-shutdown']);
      expect(signals.sent, isEmpty);

      signals.dead.add(500);
      await closing;
      expect(signals.sent, isEmpty);
    });

    test('refused while Steam runs on another display (KDE)', () async {
      environ(500, {'DISPLAY': ':0'});
      await expectLater(
        launcher().launch(bigPicture),
        throwsA(isA<ProcessLaunchException>()),
      );
      expect(started, isEmpty);
    });
  });

  test('refuses while Steam runs on another display (KDE)', () async {
    environ(500, {'DISPLAY': ':0'});
    await expectLater(
      launcher().launch(game),
      throwsA(
        isA<ProcessLaunchException>().having(
          (e) => e.reason,
          'reason',
          ProcessLaunchFailure.steamElsewhere,
        ),
      ),
    );
    expect(started, isEmpty);
  });

  group('closing the client after the game', () {
    final timers = <_Timer>[];
    final commands = <String>[];
    late bool setting;
    late bool shutdownFails;
    late bool gameStarts;
    late bool startFails;

    void client([int pid = 500]) {
      process(pid, 1, ['/home/u/.local/share/Steam/ubuntu12_32/steam']);
      environ(pid, {'DISPLAY': ':2'});
    }

    void quit(int pid) =>
        Directory('${proc.path}/$pid').deleteSync(recursive: true);

    bool running(int pid) => Directory('${proc.path}/$pid').existsSync();

    LinuxProcess port() => LinuxProcess(
      environment: const {'DISPLAY': ':2'},
      signals: signals,
      proc: ProcFs(root: proc.path),
      startDetached: (executable, arguments, cwd) async {
        commands.add([executable, ...arguments].join(' '));
        if (arguments.contains('-shutdown')) {
          if (shutdownFails) throw const ProcessException('steam', []);
          return;
        }
        if (startFails) throw const ProcessException('steam', []);
        if (!running(500)) client();
        if (gameStarts) {
          signals.dead.remove(600);
          process(600, 500, ['/x/reaper', 'SteamLaunch', 'AppId=2868840']);
        }
      },
      steamStartTimeout: const Duration(milliseconds: 30),
      pollInterval: const Duration(milliseconds: 2),
      waitExit: (_) async => false,
      closeSteamAfterGame: () => setting,
      createTimer: (delay, run) {
        final timer = _Timer(delay, run);
        timers.add(timer);
        return timer;
      },
    );

    Iterable<_Timer> pending() => timers.where((t) => !t.cancelled);
    int shutdowns() => commands.where((c) => c == 'steam -shutdown').length;
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 15));

    /// The game leaves by itself; the watcher notices.
    Future<void> end(ProcessLaunch launch) async {
      signals.dead.add(600);
      quit(600);
      await launch.process.exitCode;
      signals.dead.remove(600); // The next game reuses the pid.
    }

    setUp(() {
      timers.clear();
      commands.clear();
      setting = true;
      shutdownFails = false;
      gameStarts = true;
      startFails = false;
      quit(500);
    });

    test('quits a client the launcher started, after a delay', () async {
      final launch = await port().launch(game);
      expect(timers, isEmpty);
      await end(launch);

      expect(timers.single.delay, const Duration(seconds: 5));
      expect(shutdowns(), 0);
      timers.single.run();
      await settle();
      expect(commands.last, 'steam -shutdown');
    });

    test('a game closed from the Guide counts as an end', () async {
      final linux = port();
      final launch = await linux.launch(game);
      await linux.terminate(launch.scope, Duration.zero);
      await launch.process.exitCode;
      expect(pending(), hasLength(1));
    });

    test('never quits a client that was already running', () async {
      client();
      await end(await port().launch(game));
      expect(timers, isEmpty);
    });

    test('reads the setting when the game ends', () async {
      final launch = await port().launch(game);
      setting = false;
      await end(launch);
      expect(timers, isEmpty);
    });

    test('another game right away keeps the client, still ours', () async {
      final linux = port();
      await end(await linux.launch(game));
      final next = await linux.launch(game);
      expect(pending(), isEmpty);

      await end(next);
      pending().single.run();
      await settle();
      expect(shutdowns(), 1);
    });

    test('a launch after the shutdown waits for the client to end', () async {
      final linux = port();
      await end(await linux.launch(game));
      timers.single.run();
      await settle();
      commands.clear();

      final next = linux.launch(game);
      await settle();
      expect(commands, isEmpty);
      quit(500);
      await end(await next);

      expect(commands, ['steam -silent steam://rungameid/2868840']);
      expect(timers, hasLength(2), reason: 'the new client is ours too');
    });

    test('cancelling that wait hands nothing to Steam', () async {
      final linux = port();
      await end(await linux.launch(game));
      timers.single.run();
      await settle();
      commands.clear();

      await expectLater(
        linux.launch(game, isCancelled: () => true),
        throwsA(isA<ProcessLaunchCancelledException>()),
      );
      expect(commands, isEmpty);
    });

    test('a failed shutdown is not waited for', () async {
      shutdownFails = true;
      final linux = port();
      await end(await linux.launch(game));
      timers.single.run();
      await settle();

      await linux.launch(game);
      expect(commands.last, startsWith('steam -silent'));
    });

    test('a next launch that fails puts the shutdown back', () async {
      final linux = port();
      await end(await linux.launch(game));
      gameStarts = false;

      await expectLater(
        linux.launch(game),
        throwsA(isA<ProcessLaunchException>()),
      );
      expect(pending(), hasLength(1));
      pending().single.run();
      await settle();
      expect(shutdowns(), 1);
    });

    test('a next launch that is cancelled puts it back too', () async {
      final linux = port();
      await end(await linux.launch(game));
      gameStarts = false;

      await expectLater(
        linux.launch(game, isCancelled: () => true),
        throwsA(isA<ProcessLaunchCancelledException>()),
      );
      expect(pending(), hasLength(1));
    });

    test('a failed first launch asks nothing, but stays ours', () async {
      final linux = port();
      gameStarts = false;
      await expectLater(
        linux.launch(game),
        throwsA(isA<ProcessLaunchException>()),
      );
      expect(timers, isEmpty);

      gameStarts = true;
      await end(await linux.launch(game));
      expect(pending(), hasLength(1));
    });

    test('a client that replaced ours is left alone', () async {
      await end(await port().launch(game));
      quit(500);
      client(800);
      timers.single.run();
      await settle();
      expect(shutdowns(), 0);
    });

    test('disposing the launcher forgets the shutdown', () async {
      final linux = port();
      await end(await linux.launch(game));
      await linux.dispose();

      expect(pending(), isEmpty);
      timers.single.run();
      await settle();
      expect(shutdowns(), 0);
    });

    test('a client that cannot be started puts the shutdown back', () async {
      final linux = port();
      await end(await linux.launch(game));
      startFails = true;

      await expectLater(
        linux.launch(game),
        throwsA(isA<ProcessLaunchException>()),
      );
      expect(pending(), hasLength(1));
    });

    test('a client that did not quit is asked again later', () async {
      shutdownFails = true;
      final linux = port();
      await end(await linux.launch(game));
      timers.single.run();
      await settle();

      await end(await linux.launch(game));
      expect(timers, hasLength(2));
      timers.last.run();
      await settle();
      expect(shutdowns(), 2);
    });

    test('a cancelled wait leaves the client quitting', () async {
      final linux = port();
      await end(await linux.launch(game));
      timers.single.run();
      await settle();
      commands.clear();
      await expectLater(
        linux.launch(game, isCancelled: () => true),
        throwsA(isA<ProcessLaunchCancelledException>()),
      );
      expect(timers, hasLength(1));

      final next = linux.launch(game);
      await settle();
      expect(commands, isEmpty);
      quit(500);
      await next;
    });

    /// Without the process port, for what it does not expose.
    SteamGameLauncher steam(Future<void> Function() exited) =>
        SteamGameLauncher(
          proc: ProcFs(root: proc.path),
          startDetached: (executable, arguments, cwd) async {
            if (arguments.contains('-shutdown')) return;
            if (!running(500)) client();
            process(600, 500, ['/x/reaper', 'SteamLaunch', 'AppId=2868840']);
          },
          exited: (_) => exited(),
          display: ':2',
          pollInterval: const Duration(milliseconds: 2),
          shutdownTimeout: const Duration(milliseconds: 20),
          closeAfterGame: () => true,
          createTimer: (delay, run) {
            final timer = _Timer(delay, run);
            timers.add(timer);
            return timer;
          },
        );

    test('a client that never quits is launched on, still ours', () async {
      final launcher_ = steam(() async {});
      Future<void> play() async {
        final launch = await launcher_.launch(game.launchSpec, 2868840);
        await launch.process.exitCode;
      }

      await play();
      timers.single.run();
      await settle();

      await play();
      expect(timers, hasLength(2));
    });

    test('a game ending after dispose schedules nothing', () async {
      final gone = Completer<void>();
      final launcher_ = steam(() => gone.future);
      final launch = await launcher_.launch(game.launchSpec, 2868840);
      launcher_.dispose();
      gone.complete();
      await launch.process.exitCode;
      expect(timers, isEmpty);
    });

    /// The client found when the timer fires is not one to quit: it is then
    /// left alone for good, even if it looks like ours again.
    Future<void> disowned(void Function() before) async {
      final linux = port();
      await end(await linux.launch(game));
      before();
      timers.single.run();
      await settle();
      expect(shutdowns(), 0);

      client();
      await end(await linux.launch(game));
      expect(timers, hasLength(1), reason: 'only the fired one');
    }

    test('a client gone before the delay is disowned', () async {
      await disowned(() => quit(500));
    });

    test('a client moved to another display is disowned', () async {
      await disowned(() => environ(500, {'DISPLAY': ':0'}));
    });

    test('a launch on a client that replaced ours disowns it', () async {
      final linux = port();
      await end(await linux.launch(game));
      quit(500);
      client(800);

      await end(await linux.launch(game));
      expect(pending(), isEmpty);
    });

    test('waits for the last game to end', () async {
      const other = CatalogApplicationAdapter(
        namespace: 'steam',
        sourceId: '99',
        title: 'Other',
        launchSpec: ApplicationLaunchSpec(
          executable: 'steam',
          arguments: ['steam://rungameid/99'],
          steamAppId: 99,
        ),
      );
      final linux = port();
      final first = await linux.launch(game);
      final second = await linux.launch(other);
      await end(first);
      expect(timers, isEmpty);

      signals.dead.add(510);
      quit(510);
      await second.process.exitCode;
      expect(pending(), hasLength(1));
    });

    test("a game on someone else's client asks nothing for ours", () async {
      final linux = port();
      client();
      await end(await linux.launch(game));
      quit(500);
      gameStarts = false;

      await expectLater(
        linux.launch(game),
        throwsA(isA<ProcessLaunchException>()),
      );
      expect(timers, isEmpty);
    });

    test('the request to quit goes away with its client', () async {
      final linux = port();
      await end(await linux.launch(game));
      quit(500);
      gameStarts = false;

      await expectLater(
        linux.launch(game),
        throwsA(isA<ProcessLaunchException>()),
      );
      expect(pending(), isEmpty);
    });
  });
}
