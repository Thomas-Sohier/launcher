import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/guide_input_coordinator.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/session_cleanup.dart';

import 'support/lifecycle_fakes.dart';

/// Every step records itself, then fails when asked to.
class _Steps {
  final calls = <String>[];
  final failing = <String>{};

  Future<void> run(String step) async {
    calls.add(step);
    if (failing.contains(step)) throw StateError('$step failed');
  }
}

class _Compositor extends NoopCompositor {
  _Compositor(this.steps);
  final _Steps steps;

  @override
  Future<void> showLauncher() => steps.run('showLauncher');
}

class _Window implements GuideWindowPort {
  _Window(this.steps);
  final _Steps steps;

  @override
  Future<void> show() => steps.run('show');

  @override
  Future<void> hide() => steps.run('hide');
}

class _Process implements ProcessPort {
  _Process(this.steps);
  final _Steps steps;
  Duration? timeout;
  Completer<void>? gate;

  @override
  Future<void> terminate(ProcessScope scope, Duration timeout) async {
    this.timeout = timeout;
    await gate?.future;
    await steps.run('terminate');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Store extends MemoryPausedSessionStore {
  _Store(this.steps);
  final _Steps steps;

  @override
  Future<void> clear() => steps.run('clear');
}

class _Isolation implements InputIsolationService {
  _Isolation(this.steps);
  final _Steps steps;
  var _state = InputIsolationState.released;

  @override
  InputIsolationState get isolationState => _state;

  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) async {
    _state = InputIsolationState.acquired;
    return InputIsolationResult(
      state: _state,
      code: InputIsolationResultCode.acquired,
      generation: 1,
    );
  }

  @override
  Future<InputIsolationResult> releaseIsolation({
    Duration timeout = const Duration(seconds: 2),
    int? generation,
  }) async {
    await steps.run('release');
    _state = InputIsolationState.released;
    return InputIsolationResult(
      state: _state,
      code: InputIsolationResultCode.released,
      generation: 2,
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  const all = ['hide', 'terminate', 'clear', 'showLauncher', 'release'];
  final inst = pausedInstance(
    const MenuEntry(id: 'demo', title: 'Demo', exec: 'demo'),
  );

  late _Steps steps;
  late _Process process;
  late GuideInputCoordinator input;
  late List<(LifecycleErrorKind, String, AppInstance?)> reports;
  var closeTimeout = const Duration(seconds: 1);
  late SessionCleanup cleanup;

  setUp(() async {
    steps = _Steps();
    process = _Process(steps);
    reports = [];
    input = GuideInputCoordinator(
      service: _Isolation(steps),
      timeout: () => const Duration(seconds: 1),
      onReleaseError: (_) {},
    );
    await input.acquire();
    cleanup = SessionCleanup(
      compositor: _Compositor(steps),
      process: process,
      pausedStore: _Store(steps),
      guideWindow: _Window(steps),
      input: input,
      closeTimeout: () => closeTimeout,
      onReport: (kind, detail, [inst]) => reports.add((kind, '$detail', inst)),
    );
  });

  Future<void> run({bool everything = true, bool alreadyReported = false}) =>
      cleanup.run(
        inst,
        terminate: everything,
        clearPersisted: everything,
        hideGuide: everything,
        releaseIsolation: everything,
        alreadyReported: alreadyReported,
        suffix: ' after test',
      );

  test('runs the requested steps in order', () async {
    await run();
    expect(steps.calls, all);
    expect(reports, isEmpty);
    expect(input.held, isFalse);
  });

  test('only the launcher comes back when nothing else is asked', () async {
    await run(everything: false);
    expect(steps.calls, ['showLauncher']);
    expect(input.held, isTrue);
  });

  test('a failing step never skips the next one', () async {
    steps.failing.addAll(all);
    await run();
    expect(steps.calls, all);
    expect(reports.map((r) => r.$1), [
      LifecycleErrorKind.cleanupFailed,
      LifecycleErrorKind.cleanupFailed,
      LifecycleErrorKind.cleanupFailed,
      LifecycleErrorKind.cleanupFailed,
      LifecycleErrorKind.inputStuck,
    ]);
    expect(reports.first.$2, contains('could not hide Guide menu after test'));
    expect(reports.first.$3, same(inst));
    expect(reports.last.$3, isNull);
  });

  test(
    'an already reported failure only keeps the grabbed controller',
    () async {
      steps.failing.addAll(all);
      await run(alreadyReported: true);
      expect(steps.calls, all);
      expect(reports.single.$1, LifecycleErrorKind.inputStuck);
    },
  );

  test('the close timeout is read when the process is terminated', () async {
    closeTimeout = const Duration(seconds: 7);
    await run();
    expect(process.timeout, const Duration(seconds: 7));
  });

  test('the next steps wait for a slow termination', () async {
    process.gate = Completer<void>();
    final running = run();
    await pumpEventQueue();
    expect(steps.calls, ['hide']);
    process.gate!.complete();
    await running;
    expect(steps.calls, all);
  });
}
