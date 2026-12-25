import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/window_tracker.dart';

import 'support/lifecycle_fakes.dart';

class _Process extends NoProcessPort {
  bool alive = true;

  @override
  bool isAlive(ProcessScope scope) => alive;

  @override
  Set<int> windowPids(ProcessScope scope) => {4243};
}

/// Runs until told otherwise.
class _Handle implements ProcessHandle {
  final ended = Completer<int>();

  @override
  int get pid => 4242;

  @override
  Future<int> get exitCode => ended.future;
}

/// Announces windows on demand and records adoptions.
class _Desktop extends NoopCompositor {
  final windows = StreamController<CompositorWindowEvent>.broadcast(sync: true);
  final adopted = <int>[];
  final adoption = Completer<void>();
  final adoptions = <int, Completer<void>>{};

  @override
  Stream<CompositorWindowEvent> get onWindow => windows.stream;

  @override
  Future<void> adoptApplicationWindow(int windowId) {
    adopted.add(windowId);
    return adoptions[windowId]?.future ?? adoption.future;
  }

  void announce(CompositorWindowChange change, int id, {int pid = 4243}) =>
      windows.add(
        CompositorWindowEvent(change, CompositorWindow(id: id, pid: pid)),
      );
}

class _BrokenCompositor extends NoopCompositor {
  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) async =>
      throw const CompositorException('gone');
}

void main() {
  final inst = pausedInstance(
    const MenuEntry(
      id: 'demo',
      title: 'Demo',
      exec: 'demo',
    ).toCatalogApplication(),
  );
  const timeout = Duration(milliseconds: 50);

  WindowTracker tracker(
    _Process process, {
    CompositorPort? compositor,
    List<String>? errors,
  }) => WindowTracker(
    compositor: compositor ?? NoopCompositor(),
    process: process,
    onError: (errors ?? []).add,
    activeSession: () => null,
    onDisplayFailed: (_, _) {},
    pollInterval: const Duration(milliseconds: 5),
  );

  test('owns the windows of its processes only', () {
    final windows = tracker(_Process());
    expect(windows.owns(inst, const CompositorWindow(id: 1, pid: 4242)), true);
    expect(windows.owns(inst, const CompositorWindow(id: 1, pid: 4243)), true);
    expect(windows.owns(inst, const CompositorWindow(id: 1, pid: 7)), false);
    expect(windows.owns(inst, const CompositorWindow(id: 1)), false);
  });

  test('an announced window ends the wait, a foreign one does not', () async {
    final windows = tracker(_Process());
    final wait = windows.waitFor(
      inst,
      timeout: const Duration(seconds: 5),
      isCancelled: () => false,
    );
    for (final (id, pid) in [(1, 7), (2, 4243)]) {
      windows.handleEvent(
        CompositorWindowEvent(
          CompositorWindowChange.opened,
          CompositorWindow(id: id, pid: pid),
        ),
      );
    }
    expect((await wait)?.id, 2);
  });

  test('gives up on timeout, exit and cancellation', () async {
    Future<CompositorWindow?> wait(
      _Process process, {
      Duration timeout = const Duration(seconds: 30),
      bool cancelled = false,
    }) => tracker(
      process,
    ).waitFor(inst, timeout: timeout, isCancelled: () => cancelled);

    expect(await wait(_Process(), timeout: timeout), isNull);
    expect(await wait(_Process()..alive = false), isNull);
    expect(await wait(_Process(), cancelled: true), isNull);
  });

  test('a process that ends while starting stops the wait at once', () async {
    final process = _Process();
    final handle = _Handle();
    final windows = WindowTracker(
      compositor: NoopCompositor(),
      process: process,
      onError: (_) {},
      activeSession: () => null,
      onDisplayFailed: (_, _) {},
      pollInterval: const Duration(minutes: 1),
    );
    final wait = windows.waitFor(
      AppInstance(
        entry: inst.entry,
        launch: ProcessLaunch(
          process: handle,
          scope: const ProcessScope.group(4242),
        ),
      ),
      timeout: const Duration(minutes: 5),
      isCancelled: () => false,
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    process.alive = false;
    handle.ended.complete(1);
    expect(await wait.timeout(const Duration(seconds: 2)), isNull);
  });

  test('a failing lookup is reported and does not end the wait', () async {
    final errors = <String>[];
    final windows = tracker(
      _Process(),
      compositor: _BrokenCompositor(),
      errors: errors,
    );
    expect(
      await windows.waitFor(inst, timeout: timeout, isCancelled: () => false),
      isNull,
    );
    expect(errors.length, greaterThan(1));
    expect(errors.first, startsWith('window lookup failed during startup'));
  });

  group('the window of the active session', () {
    late _Desktop desktop;
    late AppInstance session;
    AppInstance? active;
    late List<Object> failures;
    late WindowTracker windows;

    setUp(() {
      desktop = _Desktop();
      session = pausedInstance(inst.entry)
        ..attachWindow(const CompositorWindow(id: 1, pid: 4242));
      active = session;
      failures = [];
      windows = WindowTracker(
        compositor: desktop,
        process: _Process(),
        onError: (_) {},
        activeSession: () => active,
        onDisplayFailed: (_, error) => failures.add(error),
      );
    });

    tearDown(() => windows.dispose());

    test('is detached when it closes, another one is not', () {
      desktop.announce(CompositorWindowChange.closed, 2);
      expect(session.windowId, 1);
      desktop.announce(CompositorWindowChange.closed, 1);
      expect(session.windowId, isNull);
    });

    test('becomes a newer window of the session once adopted', () async {
      desktop.announce(CompositorWindowChange.opened, 2);
      expect(session.windowId, 1);
      desktop.adoption.complete();
      await pumpEventQueue();
      expect(desktop.adopted, [2]);
      expect(session.windowId, 2);
    });

    test('ignores a foreign window and the current one', () {
      desktop.announce(CompositorWindowChange.opened, 2, pid: 7);
      desktop.announce(CompositorWindowChange.opened, 1);
      expect(desktop.adopted, isEmpty);
    });

    test('is left alone when the session ends during the adoption', () async {
      desktop.announce(CompositorWindowChange.opened, 2);
      active = null;
      desktop.adoption.complete();
      await pumpEventQueue();
      expect(session.windowId, 1);
      expect(failures, isEmpty);
    });

    test('stays when the adoption fails, which is reported', () async {
      desktop.announce(CompositorWindowChange.opened, 2);
      desktop.adoption.completeError(const CompositorException('refused'));
      await pumpEventQueue();
      expect(session.windowId, 1);
      expect(failures.single, isA<CompositorException>());
    });

    test(
      'ignores transient no-application-presented failure while starting',
      () async {
        final starting =
            AppInstance(
                entry: inst.entry,
                launch: ProcessLaunch(
                  process: _Handle(),
                  scope: const ProcessScope.group(4242),
                ),
              )
              ..transitionTo(LifecycleState.starting)
              ..attachWindow(const CompositorWindow(id: 1, pid: 4242));
        active = starting;

        desktop.announce(CompositorWindowChange.opened, 2);
        desktop.adoption.completeError(
          const CompositorException('gamescope: no application presented'),
        );
        await pumpEventQueue();
        expect(starting.windowId, 1);
        expect(failures, isEmpty);
      },
    );

    test('adopts the real window after a splash window closes', () async {
      desktop.announce(CompositorWindowChange.closed, 1);
      expect(session.windowId, isNull);

      desktop.announce(CompositorWindowChange.opened, 2);
      desktop.adoption.complete();
      await pumpEventQueue();
      expect(desktop.adopted, [2]);
      expect(session.windowId, 2);
    });

    test('serializes rapid opened events in arrival order', () async {
      final first = Completer<void>();
      final second = Completer<void>();
      desktop.adoptions[2] = first;
      desktop.adoptions[3] = second;

      desktop.announce(CompositorWindowChange.opened, 2);
      desktop.announce(CompositorWindowChange.opened, 3);
      // Window 3 must wait until window 2 finishes adopting.
      expect(desktop.adopted, [2]);

      first.complete();
      await pumpEventQueue();
      expect(session.windowId, 2);
      expect(desktop.adopted, [2, 3]);

      second.complete();
      await pumpEventQueue();
      expect(session.windowId, 3);
    });

    test('does not adopt while waitFor is pending for the session', () async {
      final starting = AppInstance(
        entry: inst.entry,
        launch: ProcessLaunch(
          process: _Handle(),
          scope: const ProcessScope.group(4242),
        ),
      );
      active = starting;
      final wait = windows.waitFor(
        starting,
        timeout: const Duration(seconds: 5),
        isCancelled: () => false,
      );
      desktop.announce(CompositorWindowChange.opened, 2);
      expect((await wait)?.id, 2);
      expect(desktop.adopted, isEmpty);
    });

    test('ignores opened events once the session is stopping or terminal', () {
      for (final state in [
        LifecycleState.stopping,
        LifecycleState.stopped,
        LifecycleState.failed,
      ]) {
        final ending = AppInstance(
          entry: inst.entry,
          launch: ProcessLaunch(
            process: _Handle(),
            scope: const ProcessScope.group(4242),
          ),
          state: state,
        );
        active = ending;
        desktop.announce(CompositorWindowChange.opened, 9);
      }
      expect(desktop.adopted, isEmpty);
    });

    test('is no longer followed after dispose', () async {
      await windows.dispose();
      desktop.announce(CompositorWindowChange.closed, 1);
      expect(session.windowId, 1);
    });
  });
}
