import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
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

class _BrokenCompositor extends NoopCompositor {
  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) async =>
      throw const CompositorException('gone');
}

void main() {
  final inst = pausedInstance(
    const MenuEntry(id: 'demo', title: 'Demo', exec: 'demo'),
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
}
