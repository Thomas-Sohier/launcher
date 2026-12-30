import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_linux_ffi/posix_signals.dart';
import 'package:switch_launcher/src/lifecycle/linux/app_cgroups.dart';
import 'package:switch_launcher/src/lifecycle/linux/proc_fs.dart';
import 'package:switch_launcher/src/lifecycle/linux/process_control.dart';
import 'package:switch_launcher/src/lifecycle/ports/process_port.dart';

const _launcher = 1;
const _apps = '/user.slice/user@1000.service/app.slice';
const _game = '$_apps/switch_launcher-game-100-7.scope';
const _tree = ProcessScope.tree(100);

/// Records the signals; a pid lives until SIGTERM, unless it ignores it.
class _Signals implements PosixSignals {
  final sent = <(int, int)>[];
  final dead = <int>{};
  final stubborn = <int>{};
  void Function(int pid)? onDeath;

  @override
  bool sendToPid(int pid, int sig) {
    sent.add((pid, sig));
    if (sig == Signals.sigkill ||
        sig == Signals.sigterm && !stubborn.contains(pid)) {
      dead.add(pid);
      onDeath?.call(pid);
    }
    return true;
  }

  @override
  bool pidAlive(int pid) => !dead.contains(pid);

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('${invocation.memberName}');
}

class _Scopes implements ScopeManager {
  final calls = <String>[];
  Future<void> Function(String unit, Set<int> pids)? move;
  Object? failure;

  @override
  Future<void> create(
    String unit,
    int pid, {
    String? boundTo,
    int? memoryHighBytes,
  }) async {
    calls.add('create $unit $pid boundTo=$boundTo');
    if (failure case final failure?) {
      Error.throwWithStackTrace(failure, StackTrace.current);
    }
    await move?.call(unit, {pid});
  }

  @override
  Future<void> attach(String unit, Set<int> pids) async {
    calls.add('attach ${pids.toList()..sort()}');
    await move?.call(unit, pids);
  }

  @override
  Future<void> stop(String unit) async {
    calls.add('stop $unit');
    if (failure case final failure?) {
      Error.throwWithStackTrace(failure, StackTrace.current);
    }
  }
}

void main() {
  late Directory root;
  late _Signals signals;
  late _Scopes scopes;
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

  String freezer(String group) =>
      File(file(group, 'cgroup.freeze')).readAsStringSync();

  setUp(() {
    root = Directory.systemTemp.createTempSync('cgroups');
    signals = _Signals();
    scopes = _Scopes();
    final proc = ProcFs(root: '${root.path}/proc');
    cgroups = AppCgroups(
      proc: proc,
      scopes: scopes,
      root: '${root.path}/cgroup',
      launcherPid: _launcher,
    );
    control = ProcessControl(proc: proc, cgroups: cgroups, signals: signals);
    process(_launcher, 0, '/user.slice/session-1.scope');
  });
  tearDown(() => root.deleteSync(recursive: true));

  group('pause and resume', () {
    test('freeze the cgroup, without a signal', () {
      process(100, 1, _game);
      process(101, 100, _game);
      cgroup(_game, [100, 101]);

      expect(control.pause(_tree), isTrue);
      expect(freezer(_game), '1');
      expect(signals.sent, isEmpty);

      expect(control.resume(_tree), isTrue);
      expect(freezer(_game), '0');
    });

    test('signal the children that live in another cgroup', () {
      process(100, 1, _game);
      process(101, 100, '$_apps/app-flatpak-org.x-101.scope');
      cgroup(_game, [100]);

      expect(control.pause(_tree), isTrue);
      expect(freezer(_game), '1');
      expect(signals.sent, [(101, Signals.sigstop)]);
      signals.sent.clear();
      control.resume(_tree);
      expect(signals.sent, contains((101, Signals.sigcont)));
    });

    test('a Flatpak application is frozen in the scope it made', () {
      const flatpak = '$_apps/app-flatpak-org.mgba-100.scope';
      process(100, 1, flatpak);
      cgroup(flatpak, [100]);
      control.pause(_tree);
      expect(freezer(flatpak), '1');
    });

    test('signals only, in a cgroup shared with something else', () {
      const shared = '/user.slice/session-1.scope';
      process(100, 1, shared);
      cgroup(shared, [1, 100]);
      expect(control.pause(_tree), isTrue);
      expect(freezer(shared), '0');
      expect(signals.sent, [(100, Signals.sigstop)]);
    });

    test('the launcher never freezes its own cgroup', () {
      const terminal = '$_apps/app-flatpak-org.terminal-9.scope';
      enter(_launcher, '$terminal/sub');
      process(100, 1, terminal);
      cgroup(terminal, [1, 100]);
      control.pause(_tree);
      expect(freezer(terminal), '0');
      expect(signals.sent, [(100, Signals.sigstop)]);
    });

    test('no cgroup freezer: signals', () {
      process(100, 1, _game);
      expect(control.pause(_tree), isTrue);
      expect(signals.sent, [(100, Signals.sigstop)]);
    });
  });

  test('members count sub-groups, and those that left the tree', () {
    process(100, 1, _game);
    cgroup(_game, [100, 150]);
    cgroup('$_game/sub', [160]);
    expect(control.allMembers(_tree), {100, 150, 160});
    expect(control.members(_tree), {100});
  });

  test('the cgroup is still known once the root process ended', () {
    process(100, 1, _game);
    cgroup(_game, [100, 101]);
    expect(cgroups.of(100), _game);
    Directory('${root.path}/proc/100').deleteSync(recursive: true);
    expect(cgroups.of(100), _game);
  });

  group('terminate', () {
    void leave(int pid) {
      final procs = File(file(_game, 'cgroup.procs'));
      procs.writeAsStringSync(
        procs.readAsLinesSync().where((l) => l != '$pid').join('\n'),
      );
    }

    test('wakes a frozen application and asks everything to exit', () async {
      process(100, 1, _game);
      cgroup(_game, [100, 150]);
      signals.onDeath = leave;
      control.pause(_tree);

      await control.terminate(_tree, const Duration(seconds: 1));
      expect(freezer(_game), '0');
      expect(
        signals.sent.where((s) => s.$2 == Signals.sigterm).map((s) => s.$1),
        unorderedEquals([100, 150]),
      );
      expect(File(file(_game, 'cgroup.kill')).readAsStringSync(), isEmpty);
    });

    test('kills the whole cgroup when something stays', () async {
      process(100, 1, _game);
      cgroup(_game, [100, 150]);
      signals
        ..onDeath = leave
        ..stubborn.add(150);
      await control.terminate(_tree, const Duration(milliseconds: 50));
      expect(File(file(_game, 'cgroup.kill')).readAsStringSync(), '1');
    });

    test('one by one on a kernel without cgroup.kill', () async {
      process(100, 1, _game);
      cgroup(_game, [100, 150], canKill: false);
      scopes.failure = StateError('no bus');
      signals
        ..onDeath = leave
        ..stubborn.add(150);
      await control.terminate(_tree, const Duration(milliseconds: 50));
      expect(signals.sent.last, (150, Signals.sigkill));
    });
  });

  group('adoption', () {
    test('moves the application, late children included', () async {
      const session = 'gamescope-session-plus@ogui.service';
      enter(_launcher, '/user.slice/user@1000.service/session.slice/$session');
      process(100, 1, '/elsewhere');
      process(101, 100, '/elsewhere');
      final held = <int>{};
      scopes.move = (unit, pids) async {
        expect('$_apps/$unit', _game);
        held.addAll(pids);
        cgroup(_game, held.toList());
        for (final pid in pids) {
          enter(pid, _game);
        }
        // Forked by a process that was not moved yet.
        if (pids.contains(101)) process(102, 101, '/elsewhere');
      };

      await cgroups.adopt(_tree, 7);
      expect(scopes.calls, [
        'create switch_launcher-game-100-7.scope 100 boundTo=$session',
        'attach [101]',
        'attach [102]',
      ]);
      expect(cgroups.of(100), _game);
    });

    test('a daemon that left the process group comes along', () async {
      process(100, 1, '/elsewhere');
      process(101, 100, '/elsewhere');
      scopes.move = (unit, pids) async {
        cgroup(_game, {100, ...pids}.toList());
        for (final pid in pids) {
          enter(pid, _game);
        }
      };
      await cgroups.adopt(const ProcessScope.group(100), 7);
      expect(scopes.calls.last, 'attach [101]');
    });

    test('nothing to bind to in a login session', () async {
      process(100, 1, '/elsewhere');
      scopes.failure = StateError('stop here');
      await cgroups.adopt(_tree, 7);
      expect(scopes.calls.single, endsWith('boundTo=null'));
    });

    test('without systemd, signals still work', () async {
      process(100, 1, '/elsewhere');
      scopes.failure = StateError('no bus');
      await cgroups.adopt(_tree, 7);
      expect(control.pause(_tree), isTrue);
      expect(signals.sent, [(100, Signals.sigstop)]);
    });
  });

  group('orphan scope cleanup', () {
    test('thaws, stops and kills leftover switch_launcher-game scopes', () async {
      enter(
        _launcher,
        '/user.slice/user-1000.slice/user@1000.service/session.slice/gamescope.service',
      );
      const orphan =
          '/user.slice/user-1000.slice/user@1000.service/app.slice/switch_launcher-game-local_longshot-999.scope';
      cgroup(orphan, [14944, 14974]);
      cgroups.freeze(orphan);
      final cleaned = await cgroups.cleanupOrphanScopes();
      expect(cleaned, 1);
      expect(scopes.calls, [
        'stop switch_launcher-game-local_longshot-999.scope',
      ]);
      expect(File(file(orphan, 'cgroup.freeze')).readAsStringSync(), '0');
      expect(File(file(orphan, 'cgroup.kill')).readAsStringSync(), '1');
    });

    test('ignores empty scopes and foreign flatpak scopes', () async {
      enter(
        _launcher,
        '/user.slice/user-1000.slice/user@1000.service/session.slice/gamescope.service',
      );
      const emptyOrphan =
          '/user.slice/user-1000.slice/user@1000.service/app.slice/switch_launcher-game-empty-1.scope';
      const flatpak =
          '/user.slice/user-1000.slice/user@1000.service/app.slice/app-flatpak-org.foo-1.scope';
      cgroup(emptyOrphan, []);
      cgroup(flatpak, [555]);
      final cleaned = await cgroups.cleanupOrphanScopes();
      expect(cleaned, 0);
      expect(scopes.calls, isEmpty);
    });
  });
}
