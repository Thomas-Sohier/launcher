import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:logging/logging.dart';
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
  bool get visible => false;

  @override
  Future<bool> drawsAboveApplication() async => false;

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
  bool resumeSucceeds = true;

  @override
  bool resume(ProcessScope scope) {
    steps.calls.add('resume');
    if (steps.failing.contains('resume')) throw StateError('resume failed');
    return resumeSucceeds;
  }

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
    const MenuEntry(
      id: 'demo',
      title: 'Demo',
      exec: 'demo',
    ).toCatalogApplication(),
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

  /// Warnings logged while [body] runs.
  Future<List<String>> warnings(Future<void> Function() body) async {
    final messages = <String>[];
    final subscription = Logger.root.onRecord
        .where((record) => record.level == Level.WARNING)
        .listen((record) => messages.add(record.message));
    await body();
    await subscription.cancel();
    return messages;
  }

  test('runs every step in order', () async {
    await cleanup.failActive(inst);
    expect(steps.calls, all);
    expect(reports, isEmpty);
    expect(input.held, isFalse);
  });

  test('an aborted startup only terminates and brings the launcher', () async {
    await cleanup.abortStartup(inst);
    expect(steps.calls, ['terminate', 'showLauncher']);
    expect(reports, isEmpty);
    expect(input.held, isTrue);
  });

  test('an aborted startup only logs its failures', () async {
    steps.failing.addAll(all);
    final logged = await warnings(() => cleanup.abortStartup(inst));
    expect(steps.calls, ['terminate', 'showLauncher']);
    expect(reports, isEmpty);
    expect(logged, [
      'Could not terminate failed launch: Bad state: terminate failed',
      'could not return to launcher: Bad state: showLauncher failed',
    ]);
  });

  test('a natural exit cleans up without terminating', () async {
    await cleanup.onNaturalExit(inst);
    expect(steps.calls, ['hide', 'clear', 'showLauncher', 'release']);
    expect(reports, isEmpty);
    expect(input.held, isFalse);
  });

  test('a failing step never skips the next one', () async {
    steps.failing.addAll(all);
    await cleanup.onNaturalExit(inst);
    expect(steps.calls, ['hide', 'clear', 'showLauncher', 'release']);
    expect(reports.map((r) => r.$1), [
      LifecycleErrorKind.cleanupFailed,
      LifecycleErrorKind.cleanupFailed,
      LifecycleErrorKind.cleanupFailed,
      LifecycleErrorKind.inputStuck,
    ]);
    expect(reports.map((r) => r.$2), [
      'could not hide Guide menu after exit: Bad state: hide failed',
      'could not clear paused session after exit: Bad state: clear failed',
      'could not return to launcher after exit: Bad state: showLauncher failed',
      startsWith(' after exit: '),
    ]);
    expect(reports.first.$3, same(inst));
    expect(reports.last.$3, isNull);
  });

  test(
    'an already reported failure only keeps the grabbed controller',
    () async {
      steps.failing.addAll(all);
      final logged = await warnings(() => cleanup.failActive(inst));
      expect(steps.calls, all);
      expect(reports.single.$1, LifecycleErrorKind.inputStuck);
      expect(reports.single.$2, startsWith(' after lifecycle failure: '));
      expect(logged, [
        ('could not hide Guide menu after lifecycle failure: '
            'Bad state: hide failed'),
        'Could not terminate application: Bad state: terminate failed',
        ('could not clear paused session after lifecycle failure: '
            'Bad state: clear failed'),
        ('could not return to launcher after lifecycle failure: '
            'Bad state: showLauncher failed'),
      ]);
    },
  );

  test('the close timeout is read when the process is terminated', () async {
    closeTimeout = const Duration(seconds: 7);
    await cleanup.failActive(inst);
    expect(process.timeout, const Duration(seconds: 7));
  });

  test('the next steps wait for a slow termination', () async {
    process.gate = Completer<void>();
    final running = cleanup.failActive(inst);
    await pumpEventQueue();
    expect(steps.calls, ['hide']);
    process.gate!.complete();
    await running;
    expect(steps.calls, all);
  });

  test('failActive resumes before terminate when requested', () async {
    await cleanup.failActive(inst, resumeBeforeTerminate: true);
    expect(steps.calls, [
      'hide',
      'resume',
      'terminate',
      'clear',
      'showLauncher',
      'release',
    ]);
    expect(reports, isEmpty);
  });

  test('failActive still terminates when resume fails or throws', () async {
    process.resumeSucceeds = false;
    final loggedRefused = await warnings(
      () => cleanup.failActive(inst, resumeBeforeTerminate: true),
    );
    expect(steps.calls, [
      'hide',
      'resume',
      'terminate',
      'clear',
      'showLauncher',
      'release',
    ]);
    expect(loggedRefused.single, contains('could not resume'));

    steps.calls.clear();
    await input.acquire();
    steps.failing.add('resume');
    final loggedThrow = await warnings(
      () => cleanup.failActive(inst, resumeBeforeTerminate: true),
    );
    expect(steps.calls, [
      'hide',
      'resume',
      'terminate',
      'clear',
      'showLauncher',
      'release',
    ]);
    expect(loggedThrow.single, contains('resume failed'));
  });

  test(
    'closeActive skips hideGuide, shows launcher first and returns the first failure',
    () async {
      expect(await cleanup.closeActive(inst), isNull);
      expect(steps.calls, ['showLauncher', 'terminate', 'clear', 'release']);
      expect(reports, isEmpty);

      steps.calls.clear();
      await input.acquire();
      steps.failing.addAll(['clear', 'showLauncher']);
      final failure = await cleanup.closeActive(inst);
      expect(
        failure,
        'could not return to launcher: Bad state: showLauncher failed',
      );
      expect(steps.calls, ['showLauncher', 'terminate', 'clear', 'release']);
      expect(reports, isEmpty);
    },
  );
}
