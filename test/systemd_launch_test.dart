import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/lifecycle/linux/app_cgroups.dart';
import 'package:switch_launcher/src/lifecycle/linux/linux_process.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/linux/process_control.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';

const _gib = 1024 * 1024 * 1024;
const _mib = 1024 * 1024;
const _launcher = 1;
const _apps = '/user.slice/user@1000.service/app.slice';
const _game = '$_apps/switch_launcher-game-100-7.scope';
const _tree = ProcessScope.tree(100);

class _FakeProcessHandle implements ProcessHandle {
  _FakeProcessHandle(this.pid);

  @override
  final int pid;

  final _exit = Completer<int>();

  @override
  Future<int> get exitCode => _exit.future;
}

class _RecordingSignals implements PosixSignals {
  final sent = <(int, int)>[];
  final dead = <int>{};
  final stubborn = <int>{};
  void Function(int pid)? onDeath;

  @override
  bool sendToPid(int pid, int sig) {
    sent.add((pid, sig));
    if (sig == Signals.sigkill ||
        (sig == Signals.sigterm && !stubborn.contains(pid))) {
      dead.add(pid);
      onDeath?.call(pid);
    }
    return true;
  }

  @override
  bool sendToGroup(int pgid, int sig) => sendToPid(pgid, sig);

  @override
  bool pidAlive(int pid) => !dead.contains(pid);

  @override
  bool groupAlive(int pgid) => !dead.contains(pgid);

  @override
  int get lastErrno => 0;
}

class _RecordingScopes implements ScopeManager {
  final created =
      <({String unit, int pid, String? boundTo, int? memoryHighBytes})>[];
  final attached = <({String unit, Set<int> pids})>[];
  final stopped = <String>[];
  Object? stopFailure;
  void Function(String unit)? onStop;

  @override
  Future<void> create(
    String unit,
    int pid, {
    String? boundTo,
    int? memoryHighBytes,
  }) async {
    created.add((
      unit: unit,
      pid: pid,
      boundTo: boundTo,
      memoryHighBytes: memoryHighBytes,
    ));
  }

  @override
  Future<void> attach(String unit, Set<int> pids) async {
    attached.add((unit: unit, pids: pids));
  }

  @override
  Future<void> stop(String unit) async {
    stopped.add(unit);
    if (stopFailure case final err?) {
      Error.throwWithStackTrace(err, StackTrace.current);
    }
    onStop?.call(unit);
  }
}

void main() {
  group('computeGameMemoryHighBytes', () {
    test('returns null when total RAM is null or below 6 GiB', () {
      expect(computeGameMemoryHighBytes(null), isNull);
      expect(computeGameMemoryHighBytes(0), isNull);
      expect(computeGameMemoryHighBytes(4 * _gib), isNull);
      expect(computeGameMemoryHighBytes(6 * _gib - 1), isNull);
    });

    test('computes ~85% MiB-aligned with 4 GiB floor', () {
      final at6 = computeGameMemoryHighBytes(6 * _gib)!;
      expect(at6 % _mib, 0);
      expect(at6, greaterThanOrEqualTo(4 * _gib));
      expect(at6, ((6 * _gib * 0.85).round()) & ~(_mib - 1));

      final at16 = computeGameMemoryHighBytes(16 * _gib)!;
      expect(at16 % _mib, 0);
      // 16 GiB * 0.85 = 13.6 GiB = 13926.4 MiB -> 13926 MiB
      expect(at16, 13926 * _mib);

      final at32 = computeGameMemoryHighBytes(32 * _gib)!;
      expect(at32 % _mib, 0);
      // 32 GiB * 0.85 = 27.2 GiB = 27852.8 MiB -> 27852 MiB
      expect(at32, 27852 * _mib);
    });

    test('readSystemTotalRamBytes parses /proc/meminfo format', () async {
      final tmp = Directory.systemTemp.createTempSync('meminfo');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final valid = File('${tmp.path}/meminfo')
        ..writeAsStringSync(
          'MemTotal:       16384000 kB\nMemFree:         1000000 kB\n',
        );
      expect(await readSystemTotalRamBytes(path: valid.path), 16384000 * 1024);

      final missingField = File('${tmp.path}/empty')
        ..writeAsStringSync('MemFree: 1000 kB\n');
      expect(await readSystemTotalRamBytes(path: missingField.path), isNull);

      expect(
        await readSystemTotalRamBytes(path: '${tmp.path}/does_not_exist'),
        isNull,
      );
    });
  });

  group('buildSystemdRunScopeArgs', () {
    const spec = ApplicationLaunchSpec(
      executable: '/usr/bin/retroarch',
      arguments: ['-L', '/cores/snes.so', '/roms/zelda.sfc'],
    );

    test('builds fixed argv without boundTo or memoryHighBytes', () {
      final args = buildSystemdRunScopeArgs(
        unit: 'switch_launcher-game-retroarch-1.scope',
        spec: spec,
      );
      expect(args, [
        '--user',
        '--scope',
        '--quiet',
        '--collect',
        '--unit=switch_launcher-game-retroarch-1.scope',
        '--slice=app.slice',
        '--property=Delegate=yes',
        '--property=OOMPolicy=kill',
        '--property=TimeoutStopUSec=5s',
        '--',
        '/usr/bin/retroarch',
        '-L',
        '/cores/snes.so',
        '/roms/zelda.sfc',
      ]);
    });

    test('includes BindsTo, After and MemoryHigh when provided', () {
      final args = buildSystemdRunScopeArgs(
        unit: 'switch_launcher-game-retroarch-2.scope',
        spec: spec,
        boundTo: 'gamescope-session-plus@ogui.service',
        memoryHighBytes: 13926 * _mib,
      );
      expect(args, [
        '--user',
        '--scope',
        '--quiet',
        '--collect',
        '--unit=switch_launcher-game-retroarch-2.scope',
        '--slice=app.slice',
        '--property=Delegate=yes',
        '--property=OOMPolicy=kill',
        '--property=TimeoutStopUSec=5s',
        '--property=BindsTo=gamescope-session-plus@ogui.service',
        '--property=After=gamescope-session-plus@ogui.service',
        '--property=MemoryHigh=${13926 * _mib}',
        '--',
        '/usr/bin/retroarch',
        '-L',
        '/cores/snes.so',
        '/roms/zelda.sfc',
      ]);
    });
  });

  group('AppCgroups unit names & adoption MemoryHigh', () {
    late Directory root;
    late _RecordingScopes scopes;
    late AppCgroups cgroups;

    setUp(() {
      root = Directory.systemTemp.createTempSync('cgroups_units');
      scopes = _RecordingScopes();
      cgroups = AppCgroups(
        proc: ProcFs(root: '${root.path}/proc'),
        scopes: scopes,
        root: '${root.path}/cgroup',
        launcherPid: _launcher,
        readTotalRamBytes: () async => 16 * _gib,
      );
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('ownUnitName matches launcher scopes and rejects foreign ones', () {
      expect(cgroups.ownUnitName(_game), 'switch_launcher-game-100-7.scope');
      expect(
        cgroups.ownUnitName('$_game/sub-cgroup'),
        'switch_launcher-game-100-7.scope',
      );
      expect(
        cgroups.ownUnitName('$_apps/app-flatpak-org.mgba-100.scope'),
        isNull,
      );
      expect(cgroups.ownUnitName('/user.slice/session-1.scope'), isNull);
      expect(cgroups.ownUnitName('$_apps/switch_launcher-game-.scope'), isNull);
    });

    test('unitNameForLaunch sanitizes, truncates to 32 chars, and matches', () {
      final sanitized = cgroups.unitNameForLaunch(
        'steam:12345/My Game@v1.0',
        42,
      );
      expect(
        sanitized,
        'switch_launcher-game-steam_12345_My_Game_v1_0-42.scope',
      );
      expect(cgroups.ownUnitName('$_apps/$sanitized'), sanitized);

      final longId = 'a' * 50;
      final truncated = cgroups.unitNameForLaunch(longId, 9);
      expect(truncated, 'switch_launcher-game-${'a' * 32}-9.scope');
      expect(cgroups.ownUnitName('$_apps/$truncated'), truncated);

      final empty = cgroups.unitNameForLaunch('', 7);
      expect(empty, 'switch_launcher-game-app-7.scope');
      expect(cgroups.ownUnitName('$_apps/$empty'), empty);
    });

    test(
      'adopt forwards computed memoryHighBytes to ScopeManager.create',
      () async {
        await cgroups.adopt(const ProcessScope.tree(200), 11);
        expect(scopes.created, hasLength(1));
        expect(scopes.created.single.unit, 'switch_launcher-game-200-11.scope');
        expect(scopes.created.single.memoryHighBytes, 13926 * _mib);
      },
    );
  });

  group('ProcessControl.terminate forced kill fallback order', () {
    late Directory root;
    late _RecordingSignals signals;
    late _RecordingScopes scopes;
    late AppCgroups cgroups;
    late ProcessControl control;

    String file(String group, String name) => '${root.path}/cgroup$group/$name';

    void enter(int pid, String group) =>
        File('${root.path}/proc/$pid/cgroup').writeAsStringSync('0::$group\n');

    void process(int pid, int parent, [String? group]) {
      Directory('${root.path}/proc/$pid').createSync(recursive: true);
      File('${root.path}/proc/$pid/stat').writeAsStringSync(
        '$pid (x) S $parent $pid 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 7 0',
      );
      if (group != null) enter(pid, group);
    }

    void cgroup(String group, List<int> pids, {bool canKill = true}) {
      Directory('${root.path}/cgroup$group').createSync(recursive: true);
      File(file(group, 'cgroup.procs')).writeAsStringSync(pids.join('\n'));
      File(file(group, 'cgroup.freeze')).writeAsStringSync('0');
      if (canKill) File(file(group, 'cgroup.kill')).writeAsStringSync('');
    }

    void leave(int pid) {
      final procs = File(file(_game, 'cgroup.procs'));
      if (!procs.existsSync()) return;
      procs.writeAsStringSync(
        procs.readAsLinesSync().where((l) => l != '$pid').join('\n'),
      );
    }

    setUp(() {
      root = Directory.systemTemp.createTempSync('terminate_order');
      signals = _RecordingSignals();
      scopes = _RecordingScopes();
      final proc = ProcFs(root: '${root.path}/proc');
      cgroups = AppCgroups(
        proc: proc,
        scopes: scopes,
        root: '${root.path}/cgroup',
        launcherPid: _launcher,
        readTotalRamBytes: () async => null,
      );
      control = ProcessControl(proc: proc, cgroups: cgroups, signals: signals);
      process(_launcher, 0, '/user.slice/session-1.scope');
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('cgroup.kill succeeds -> skips StopUnit and POSIX SIGKILL', () async {
      process(100, 1, _game);
      cgroup(_game, [100, 150]);
      signals
        ..onDeath = leave
        ..stubborn.add(150);

      await control.terminate(_tree, const Duration(milliseconds: 40));

      expect(File(file(_game, 'cgroup.kill')).readAsStringSync(), '1');
      expect(scopes.stopped, isEmpty);
      expect(signals.sent.where((s) => s.$2 == Signals.sigkill), isEmpty);
    });

    test(
      'cgroup.kill fails -> calls StopUnit and skips POSIX SIGKILL',
      () async {
        process(100, 1, _game);
        cgroup(_game, [100, 150], canKill: false);
        signals
          ..onDeath = leave
          ..stubborn.addAll([100, 150]);
        scopes.onStop = (_) {
          signals.dead.addAll([100, 150]);
          File(file(_game, 'cgroup.procs')).writeAsStringSync('');
        };

        await control.terminate(_tree, const Duration(milliseconds: 40));

        expect(scopes.stopped, ['switch_launcher-game-100-7.scope']);
        expect(signals.sent.where((s) => s.$2 == Signals.sigkill), isEmpty);
      },
    );

    test(
      'both cgroup.kill and StopUnit fail -> falls back to POSIX SIGKILL',
      () async {
        process(100, 1, _game);
        cgroup(_game, [100, 150], canKill: false);
        scopes.stopFailure = StateError('systemd bus unavailable');
        signals
          ..onDeath = leave
          ..stubborn.addAll([100, 150]);

        await control.terminate(_tree, const Duration(milliseconds: 40));

        expect(scopes.stopped, ['switch_launcher-game-100-7.scope']);
        expect(
          signals.sent.where((s) => s.$2 == Signals.sigkill).map((s) => s.$1),
          containsAll([100, 150]),
        );
      },
    );

    test(
      'foreign Flatpak scope skips StopUnit and falls back to POSIX SIGKILL',
      () async {
        const flatpak = '$_apps/app-flatpak-org.mgba-100.scope';
        process(100, 1, flatpak);
        cgroup(flatpak, [100], canKill: false);
        signals
          ..stubborn.add(100)
          ..onDeath = (_) =>
              File(file(flatpak, 'cgroup.procs')).writeAsStringSync('');

        await control.terminate(_tree, const Duration(milliseconds: 40));

        expect(scopes.stopped, isEmpty);
        expect(
          signals.sent.where((s) => s.$2 == Signals.sigkill),
          contains((100, Signals.sigkill)),
        );
      },
    );
  });

  group('LinuxProcess systemd-run launch & fallback', () {
    late Directory root;
    late _RecordingScopes scopes;
    late List<({String exe, List<String> args, String? cwd})> started;

    void writeProc(int pid, {required int pgid, String? cgroup}) {
      Directory('${root.path}/proc/$pid').createSync(recursive: true);
      File('${root.path}/proc/$pid/stat').writeAsStringSync(
        '$pid (game) S 1 $pgid 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 555 0',
      );
      if (cgroup != null) {
        File('${root.path}/proc/$pid/cgroup').writeAsStringSync('0::$cgroup\n');
      }
    }

    setUp(() {
      root = Directory.systemTemp.createTempSync('linux_process_systemd');
      scopes = _RecordingScopes();
      started = [];
      writeProc(
        pid,
        pgid: pid,
        cgroup:
            '/user.slice/user@1000.service/session.slice/gamescope-session-plus@ogui.service',
      );
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('uses systemd-run when available and skips adopt()', () async {
      writeProc(4242, pgid: pid);
      final port = LinuxProcess(
        environment: const {},
        proc: ProcFs(root: '${root.path}/proc'),
        scopes: scopes,
        cgroupRoot: '${root.path}/cgroup',
        hasSystemdRun: () async => true,
        totalRamBytes: 16 * _gib,
        startProcess: (exe, args, {workingDirectory, environment}) async {
          started.add((exe: exe, args: args, cwd: workingDirectory));
          return _FakeProcessHandle(4242);
        },
      );

      final app = const MenuEntry(
        id: 'retroarch',
        title: 'RetroArch',
        exec: '/usr/bin/retroarch',
        args: ['--fullscreen'],
      ).toCatalogApplication();

      final launch = await port.launch(app);
      // Give any accidental unawaited adopt() a chance to run.
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(launch.pid, 4242);
      expect(launch.scope, const ProcessScope.tree(4242));
      expect(launch.startTimeTicks, 555);
      expect(started, hasLength(1));
      expect(started.single.exe, 'systemd-run');
      expect(
        started.single.args,
        containsAllInOrder([
          '--user',
          '--scope',
          '--quiet',
          '--collect',
          '--slice=app.slice',
          '--property=Delegate=yes',
          '--property=OOMPolicy=kill',
          '--property=TimeoutStopUSec=5s',
          '--property=BindsTo=gamescope-session-plus@ogui.service',
          '--property=After=gamescope-session-plus@ogui.service',
          '--property=MemoryHigh=${13926 * _mib}',
          '--',
          '/usr/bin/retroarch',
          '--fullscreen',
        ]),
      );
      final unitArg = started.single.args.firstWhere(
        (a) => a.startsWith('--unit='),
      );
      expect(
        unitArg,
        matches(
          RegExp(r'^--unit=switch_launcher-game-[A-Za-z0-9_-]+-\d+\.scope$'),
        ),
      );
      expect(unitArg, contains('retroarch'));
      expect(scopes.created, isEmpty);
    });

    test(
      'falls back to setsid + adopt() when systemd-run is unavailable',
      () async {
        writeProc(5151, pgid: 5151);
        final port = LinuxProcess(
          environment: const {},
          proc: ProcFs(root: '${root.path}/proc'),
          scopes: scopes,
          cgroupRoot: '${root.path}/cgroup',
          hasSystemdRun: () async => false,
          totalRamBytes: 16 * _gib,
          startProcess: (exe, args, {workingDirectory, environment}) async {
            started.add((exe: exe, args: args, cwd: workingDirectory));
            return _FakeProcessHandle(5151);
          },
        );

        final app = const MenuEntry(
          id: 'retroarch',
          title: 'RetroArch',
          exec: '/usr/bin/retroarch',
          args: ['--fullscreen'],
        ).toCatalogApplication();

        final launch = await port.launch(app);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(launch.pid, 5151);
        expect(launch.scope, const ProcessScope.group(5151));
        expect(started, hasLength(1));
        expect(started.single.exe, 'setsid');
        expect(started.single.args, [
          '--',
          '/usr/bin/retroarch',
          '--fullscreen',
        ]);
        expect(scopes.created, hasLength(1));
        expect(scopes.created.single.pid, 5151);
        expect(scopes.created.single.memoryHighBytes, 13926 * _mib);
      },
    );

    test(
      'falls back to setsid + adopt() when systemd-run throws ProcessException',
      () async {
        writeProc(6161, pgid: 6161);
        final port = LinuxProcess(
          environment: const {},
          proc: ProcFs(root: '${root.path}/proc'),
          scopes: scopes,
          cgroupRoot: '${root.path}/cgroup',
          hasSystemdRun: () async => true,
          totalRamBytes: 16 * _gib,
          startProcess: (exe, args, {workingDirectory, environment}) async {
            started.add((exe: exe, args: args, cwd: workingDirectory));
            if (exe == 'systemd-run') {
              throw const ProcessException(
                'systemd-run',
                [],
                'No such file',
                2,
              );
            }
            return _FakeProcessHandle(6161);
          },
        );

        final app = const MenuEntry(
          id: 'retroarch',
          title: 'RetroArch',
          exec: '/usr/bin/retroarch',
        ).toCatalogApplication();

        final launch = await port.launch(app);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(started.map((s) => s.exe).toList(), ['systemd-run', 'setsid']);
        expect(launch.scope, const ProcessScope.group(6161));
        expect(scopes.created, hasLength(1));
        expect(scopes.created.single.pid, 6161);
      },
    );

    test('never wraps flatpak in systemd-run or calls adopt()', () async {
      writeProc(7171, pgid: 7171);
      final port = LinuxProcess(
        environment: const {},
        proc: ProcFs(root: '${root.path}/proc'),
        scopes: scopes,
        cgroupRoot: '${root.path}/cgroup',
        hasSystemdRun: () async => true,
        totalRamBytes: 16 * _gib,
        startProcess: (exe, args, {workingDirectory, environment}) async {
          started.add((exe: exe, args: args, cwd: workingDirectory));
          return _FakeProcessHandle(7171);
        },
      );

      final app = const MenuEntry(
        id: 'mgba',
        title: 'mGBA',
        exec: '/usr/bin/flatpak',
        args: ['run', 'io.mgba.mGBA'],
      ).toCatalogApplication();

      await port.launch(app);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(started.single.exe, 'setsid');
      expect(scopes.created, isEmpty);
    });
  });
}
