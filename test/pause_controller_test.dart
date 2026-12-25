import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/lifecycle/pause_controller.dart';

import 'support/lifecycle_fakes.dart';

/// Every step records itself, then fails when asked to. [vanishDuring] ends
/// the session while that step is awaited.
class _Steps {
  final calls = <String>[];
  final failing = <String>{};
  String? vanishDuring;
  bool active = true;

  void run(String step) {
    calls.add(step);
    if (vanishDuring == step) active = false;
    if (failing.contains(step)) throw StateError('$step failed');
  }
}

class _Compositor extends NoopCompositor {
  _Compositor(this.steps);
  final _Steps steps;

  @override
  Future<void> showApplication(int? windowId) async =>
      steps.run('showApplication');

  @override
  Future<void> showLauncher() async => steps.run('showLauncher');
}

class _Process implements ProcessPort {
  _Process(this.steps);
  final _Steps steps;
  bool signalled = true;

  /// Answers of the successive liveness checks, then true.
  final alive = <bool>[];

  @override
  bool pause(ProcessScope scope) {
    steps.run('SIGSTOP');
    return signalled;
  }

  @override
  bool resume(ProcessScope scope) {
    steps.run('SIGCONT');
    return signalled;
  }

  @override
  bool isAlive(ProcessScope scope) {
    steps.run('isAlive');
    return alive.isEmpty || alive.removeAt(0);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Store extends MemoryPausedSessionStore {
  _Store(this.steps);
  final _Steps steps;

  @override
  Future<void> write(ProcessIdentity session) async {
    steps.run('write');
    await super.write(session);
  }

  @override
  Future<void> clear() async {
    steps.run('clear');
    await super.clear();
  }
}

void main() {
  late _Steps steps;
  late _Process process;
  late _Store store;
  late PauseController controller;

  setUp(() {
    steps = _Steps();
    process = _Process(steps);
    store = _Store(steps);
    controller = PauseController(
      compositor: _Compositor(steps),
      process: process,
      pausedStore: store,
      emit: (inst, to) {
        steps.calls.add(to.name);
        inst.transitionTo(to);
      },
      isActive: (_) => steps.active,
    );
  });

  AppInstance paused() => pausedInstance(
    const MenuEntry(
      id: 'demo',
      title: 'Demo',
      exec: 'demo',
    ).toCatalogApplication(),
  );

  AppInstance running() => paused()
    ..transitionTo(LifecycleState.resuming)
    ..transitionTo(LifecycleState.running);

  group('pause', () {
    Future<PauseFailed> failure(AppInstance inst) async =>
        await controller.pause(inst, context: 'test') as PauseFailed;

    test('records the session before SIGSTOP', () async {
      final inst = running();
      final result = await controller.pause(inst, context: 'test');
      expect(result, isA<PauseSucceeded>());
      expect(steps.calls, [
        'pausing',
        'write',
        'SIGSTOP',
        'isAlive',
        'showLauncher',
        'paused',
      ]);
      expect(store.session, isNotNull);
    });

    test('never signals a session it could not record', () async {
      steps.failing.add('write');
      final result = await failure(running());
      expect(result.kind, LifecycleErrorKind.pauseFailed);
      expect(result.reason, contains('could not be persisted'));
      expect(steps.calls, ['pausing', 'write']);
    });

    for (final (name, arrange, kind) in [
      (
        'a refused SIGSTOP',
        () => process.signalled = false,
        LifecycleErrorKind.pauseFailed,
      ),
      (
        'a SIGSTOP that throws',
        () => steps.failing.add('SIGSTOP'),
        LifecycleErrorKind.pauseFailed,
      ),
      (
        'a process that exited',
        () => process.alive.add(false),
        LifecycleErrorKind.appStopped,
      ),
      (
        'a launcher that cannot be shown',
        () => steps.failing.add('showLauncher'),
        LifecycleErrorKind.pauseFailed,
      ),
    ]) {
      test('$name fails and clears the record', () async {
        arrange();
        final inst = running();
        expect((await failure(inst)).kind, kind);
        expect(inst.state, LifecycleState.pausing);
        expect(store.session, isNull);
      });
    }

    test('wakes the process before clearing when showLauncher fails', () async {
      steps.failing.add('showLauncher');
      final inst = running();
      final result = await failure(inst);
      expect(result.kind, LifecycleErrorKind.pauseFailed);
      expect(result.reason, contains('could not return to launcher'));
      expect(steps.calls, [
        'pausing',
        'write',
        'SIGSTOP',
        'isAlive',
        'showLauncher',
        'SIGCONT',
        'clear',
      ]);
      expect(store.session, isNull);
    });

    test(
      'keeps the original failure when resuming after showLauncher fails',
      () async {
        steps.failing.addAll(['showLauncher', 'SIGCONT']);
        final result = await failure(running());
        expect(result.reason, contains('could not return to launcher'));
        expect(steps.calls, [
          'pausing',
          'write',
          'SIGSTOP',
          'isAlive',
          'showLauncher',
          'SIGCONT',
          'clear',
        ]);
        expect(store.session, isNull);
      },
    );

    test('never signals SIGCONT when SIGSTOP fails or process died', () async {
      process.signalled = false;
      await failure(running());
      expect(steps.calls, isNot(contains('SIGCONT')));

      steps.calls.clear();
      process
        ..signalled = true
        ..alive.add(false);
      await failure(running());
      expect(steps.calls, isNot(contains('SIGCONT')));
    });

    test('a record that cannot be cleared keeps the first failure', () async {
      steps.failing.addAll(['showLauncher', 'clear']);
      final result = await failure(running());
      expect(result.reason, contains('could not return to launcher'));
    });
  });

  group('resume', () {
    test('wakes, presents, then forgets a paused application', () async {
      final inst = paused();
      expect(await controller.resume(inst), isA<ResumeSucceeded>());
      expect(steps.calls, [
        'resuming',
        'SIGCONT',
        'isAlive',
        'showApplication',
        'isAlive',
        'clear',
        'running',
      ]);
    });

    test('only presents an application that was never paused', () async {
      expect(await controller.resume(running()), isA<ResumeSucceeded>());
      expect(steps.calls, ['showApplication', 'isAlive']);
    });

    for (final (name, arrange) in [
      ('a refused SIGCONT', () => process.signalled = false),
      ('a SIGCONT that throws', () => steps.failing.add('SIGCONT')),
      ('an exit while resuming', () => process.alive.add(false)),
      ('an exit while presenting', () => process.alive.addAll([true, false])),
      ('a presentation failure', () => steps.failing.add('showApplication')),
      ('a record that cannot be cleared', () => steps.failing.add('clear')),
    ]) {
      test('$name loses a resuming session', () async {
        arrange();
        final inst = paused();
        expect(await controller.resume(inst), isA<ResumeSessionLost>());
        expect(inst.state, LifecycleState.resuming);
      });
    }

    test('a presentation failure keeps a running application', () async {
      steps.failing.add('showApplication');
      final inst = running();
      expect(await controller.resume(inst), isA<ResumePresentationFailed>());
      expect(inst.state, LifecycleState.running);
    });

    test('a running application that died is lost', () async {
      // Dead for both the check and the classification of its failure.
      process.alive.addAll([false, false]);
      expect(await controller.resume(running()), isA<ResumeSessionLost>());
    });

    test('a running application that cannot be inspected is lost', () async {
      steps.failing.add('isAlive');
      expect(await controller.resume(running()), isA<ResumeSessionLost>());
    });

    for (final step in ['showApplication', 'clear']) {
      for (final fails in [false, true]) {
        final outcome = fails ? 'failing' : 'succeeding';
        test('a session ending during a $outcome $step is gone', () async {
          steps.vanishDuring = step;
          if (fails) steps.failing.add(step);
          final inst = paused();
          expect(await controller.resume(inst), isA<ResumeSessionGone>());
          expect(steps.calls.last, step);
          expect(inst.state, LifecycleState.resuming);
        });
      }
    }
  });
}
