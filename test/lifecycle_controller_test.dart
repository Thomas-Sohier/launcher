import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

const _options = LifecycleOptions(
  launcherWorkspace: 1,
  appWorkspace: 2,
  launcherAppId: 'fl_launcher',
  launchTimeout: Duration(milliseconds: 100),
  closeTimeout: Duration(milliseconds: 100),
);

const _entry = MenuEntry(id: 'demo', title: 'Demo', exec: 'demo');

class _FakeProcessHandle implements ProcessHandle {
  _FakeProcessHandle(this.pid);
  @override
  final int pid;
  final _exit = Completer<int>();
  @override
  Future<int> get exitCode => _exit.future;
}

class _FakeProcess implements ProcessPort {
  int launches = 0;
  bool alive = true;
  int? descendantChecksBeforeExit;
  int _aliveChecks = 0;
  bool stopSucceeds = true;
  bool continueSucceeds = true;
  late final _FakeProcessHandle handle;
  final events = <String>[];

  @override
  Future<ProcessLaunch> launch(CatalogApplication application) async {
    launches++;
    handle = _FakeProcessHandle(101);
    return ProcessLaunch(process: handle, pid: 101, pgid: 202);
  }

  @override
  bool stopGroup(int pgid) {
    events.add('stop');
    return stopSucceeds;
  }

  @override
  bool continueGroup(int pgid) {
    events.add('continue');
    return continueSucceeds;
  }

  @override
  bool groupAlive(int pgid) {
    if (descendantChecksBeforeExit case final limit?) {
      return _aliveChecks++ < limit;
    }
    return alive;
  }

  void exitLeader() => handle._exit.complete(0);

  @override
  bool pidInGroup(int pid, int pgid) => pid == 101;

  @override
  Set<int> groupPids(int pgid) => {101};

  @override
  Future<void> terminateGroup(int pgid, Duration timeout) async {
    events.add('terminate');
    alive = false;
  }
}

class _StaleIdentityProcess extends _FakeProcess
    implements ProcessIdentityPort {
  @override
  bool identityMatches(PausedSessionRecord record) => false;
}

class _FakeSway implements SwayPort {
  final _windows = StreamController<SwayWindowEvent>.broadcast();
  final commands = <String>[];
  bool closed = false;

  @override
  Stream<SwayWindowEvent> get onWindow => _windows.stream;

  @override
  Future<Map<String, dynamic>> getTree() async => const {};

  @override
  Map<String, dynamic>? findWindowByPids(
      Map<String, dynamic> tree, Set<int> pids) {
    if (pids.contains(101)) {
      return const {
        'id': 303,
        'pid': 101,
        'app_id': 'demo',
      };
    }
    return null;
  }

  @override
  Future<bool> runCommand(String command) async {
    commands.add(command);
    return true;
  }

  @override
  Future<void> close() async {
    closed = true;
    await _windows.close();
  }
}

class _FakeStore implements PausedSessionStore {
  PausedSessionRecord? record;
  bool failWrite = false;
  int writes = 0;
  int clears = 0;

  @override
  Future<PausedSessionRecord?> read() async => record;

  @override
  Future<void> write(PausedSessionRecord value) async {
    writes++;
    if (failWrite) throw StateError('disk full');
    record = value;
  }

  @override
  Future<void> clear() async {
    clears++;
    record = null;
  }
}

AppController _controller(
  _FakeProcess process,
  _FakeSway sway,
  _FakeStore store,
) =>
    AppController(
      sway: sway,
      options: _options,
      process: process,
      pausedStore: store,
    );

void main() {
  test('reserves the session before awaiting spawn', () async {
    final process = _FakeProcess();
    final sway = _FakeSway();
    final store = _FakeStore();
    final controller = _controller(process, sway, store);
    addTearDown(controller.dispose);

    await Future.wait([controller.launch(_entry), controller.launch(_entry)]);

    expect(process.launches, 1);
    expect(controller.state, LifecycleState.running);
    expect(sway.commands, hasLength(1));
  });

  test('close is idempotent and publishes stopped', () async {
    final process = _FakeProcess();
    final sway = _FakeSway();
    final controller = _controller(process, sway, _FakeStore());
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    await Future.wait([controller.closeActive(), controller.closeActive()]);

    expect(controller.active, isNull);
    expect(controller.state, LifecycleState.stopped);
    expect(process.events, ['terminate']);
  });

  test('leader exit keeps tracking live descendants', () async {
    final process = _FakeProcess()..descendantChecksBeforeExit = 3;
    final controller = _controller(process, _FakeSway(), _FakeStore());
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    process.exitLeader();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(controller.active, isNotNull);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(controller.state, LifecycleState.stopped);
    expect(controller.active, isNull);
  });

  test('stale recovery identity never receives SIGCONT', () async {
    final process = _StaleIdentityProcess();
    final sway = _FakeSway();
    final store = _FakeStore()
      ..record = const PausedSessionRecord(
        pid: 101,
        pgid: 202,
        startTimeTicks: 12,
      );
    final controller = _controller(process, sway, store);
    addTearDown(controller.dispose);

    await controller.recoverOrphans();

    expect(process.events, isEmpty);
    expect(store.record, isNotNull);
  });

  test('persistence failure prevents SIGSTOP', () async {
    final process = _FakeProcess();
    final sway = _FakeSway();
    final store = _FakeStore()..failWrite = true;
    final controller = _controller(process, sway, store);
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    await controller.pause();

    expect(process.events, ['terminate']);
    expect(controller.active, isNull);
    expect(controller.state, LifecycleState.stopped);
  });
}
