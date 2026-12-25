import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/launch_pipeline.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/window_tracker.dart';

import 'support/lifecycle_fakes.dart';

final _entry = const MenuEntry(
  id: 'demo',
  title: 'Demo',
  exec: 'demo',
).toCatalogApplication();

class _Process extends NoProcessPort {
  /// Thrown by [launch] instead of following a process.
  Object? refusal;
  bool Function()? cancelled;

  @override
  Future<ProcessLaunch> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  }) async {
    cancelled = isCancelled;
    if (refusal case final error?) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
    final session = pausedInstance(application);
    return ProcessLaunch(process: session.process, scope: session.scope);
  }

  @override
  bool isAlive(ProcessScope scope) => true;

  @override
  Set<int> windowPids(ProcessScope scope) => const {};
}

/// [closeDuring] ends the session while that step is awaited.
class _Compositor extends NoopCompositor {
  bool hasWindow = true;
  bool failPresentation = false;
  String? closeDuring;
  bool starting = true;
  final presented = <int>[];

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) async {
    if (closeDuring == 'find') starting = false;
    return hasWindow ? const CompositorWindow(id: 3, pid: 4242) : null;
  }

  @override
  Future<void> presentApplication(
    int windowId, {
    required bool fullscreen,
  }) async {
    presented.add(windowId);
    if (closeDuring == 'present') starting = false;
    if (failPresentation) throw const CompositorException('refused');
  }
}

void main() {
  late _Process process;
  late _Compositor compositor;
  late List<AppInstance> followed;

  setUp(() {
    process = _Process();
    compositor = _Compositor();
    followed = [];
  });

  Future<LaunchOutcome> run() {
    final windows = WindowTracker(
      compositor: compositor,
      process: process,
      onError: (_) {},
      activeSession: () => null,
      onDisplayFailed: (_, _) {},
      pollInterval: const Duration(milliseconds: 5),
    );
    return LaunchPipeline(
      compositor: compositor,
      process: process,
      windows: windows,
      options: () => const LifecycleOptions(
        launchTimeout: Duration(milliseconds: 20),
        closeTimeout: Duration(milliseconds: 20),
      ),
    ).run(
      _entry,
      isCancelled: () => true,
      isDisposed: () => false,
      onFollowed: followed.add,
      isStarting: (_) => compositor.starting,
    );
  }

  test('presents the window of the followed process', () async {
    final outcome = await run() as LaunchPresented;
    expect(followed, [outcome.inst]);
    expect(outcome.inst.windowId, 3);
    expect(compositor.presented, [3]);
    expect(process.cancelled!(), isTrue);
  });

  test('a cancelled launch follows no process', () async {
    process.refusal = const ProcessLaunchCancelledException();
    expect(await run(), isA<LaunchCancelled>());
    expect(followed, isEmpty);
  });

  for (final (refusal, kind) in [
    (
      const ProcessLaunchException(ProcessLaunchFailure.steamElsewhere),
      LifecycleErrorKind.steamElsewhere,
    ),
    (
      const ProcessLaunchException(ProcessLaunchFailure.steamNotStarted),
      LifecycleErrorKind.steamNotStarted,
    ),
    (StateError('no such file'), LifecycleErrorKind.launchFailed),
  ]) {
    test('$refusal does not start and is ${kind.name}', () async {
      process.refusal = refusal;
      final outcome = await run() as LaunchNotStarted;
      expect(outcome.kind, kind);
      expect(outcome.detail, same(refusal));
      expect(followed, isEmpty);
    });
  }

  test('a process without a window fails to start', () async {
    compositor.hasWindow = false;
    final outcome = await run() as LaunchStartFailed;
    expect(outcome.inst, followed.single);
    expect(outcome.kind, LifecycleErrorKind.noWindow);
    expect(outcome.reason, 'no window appeared within timeout');
    expect(outcome.presentationAttempted, isFalse);
  });

  test('a refused presentation fails to start', () async {
    compositor.failPresentation = true;
    final outcome = await run() as LaunchStartFailed;
    expect(outcome.kind, LifecycleErrorKind.launchFailed);
    expect(outcome.reason, startsWith('lifecycle setup failed'));
    expect(outcome.presentationAttempted, isTrue);
  });

  test('a close before the window presents nothing', () async {
    compositor.closeDuring = 'find';
    final outcome = await run() as LaunchAbandoned;
    expect(outcome.presentationAttempted, isFalse);
    expect(compositor.presented, isEmpty);
  });

  for (final fails in [false, true]) {
    final name = fails ? 'failing' : 'succeeding';
    test('a close during a $name presentation is abandoned', () async {
      compositor
        ..closeDuring = 'present'
        ..failPresentation = fails;
      final outcome = await run() as LaunchAbandoned;
      expect(outcome.presentationAttempted, isTrue);
    });
  }
}
