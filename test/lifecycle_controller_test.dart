import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

const _options = LifecycleOptions(
  launchTimeout: Duration(milliseconds: 100),
  closeTimeout: Duration(milliseconds: 100),
);

final _entry = const MenuEntry(
  id: 'demo',
  title: 'Demo',
  exec: 'demo',
).toCatalogApplication();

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

  /// Completed when the last process of the group is gone.
  final groupGone = Completer<void>();
  bool stopSucceeds = true;
  bool continueSucceeds = true;
  late _FakeProcessHandle handle;
  final events = <String>[];

  @override
  Future<ProcessLaunch> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  }) async {
    launches++;
    handle = _FakeProcessHandle(101);
    return ProcessLaunch(process: handle, scope: const ProcessScope.group(202));
  }

  @override
  bool pause(ProcessScope scope) {
    events.add('stop');
    return stopSucceeds;
  }

  @override
  bool resume(ProcessScope scope) {
    events.add('continue');
    return continueSucceeds;
  }

  @override
  bool isAlive(ProcessScope scope) => alive;

  @override
  Future<void> exited(ProcessScope scope) async {
    if (alive) await groupGone.future;
  }

  @override
  Future<int> cleanupOrphanScopes() async => 0;

  @override
  Future<void> dispose() async {}

  void exitLeader() => handle._exit.complete(0);

  @override
  bool matches(ProcessIdentity identity) => true;

  @override
  Set<int> windowPids(ProcessScope scope) => {101};

  @override
  Future<void> terminate(ProcessScope scope, Duration timeout) async {
    events.add('terminate');
    alive = false;
  }
}

class _StaleIdentityProcess extends _FakeProcess {
  @override
  bool matches(ProcessIdentity identity) => false;
}

class _FakeIsolation implements InputIsolationService {
  InputIsolationCapabilities capabilities = const InputIsolationCapabilities(
    evdevGrab: true,
    neutralState: true,
    hotplugReacquisition: true,
    continuousHotplugCoverage: false,
  );
  InputIsolationResultCode acquireCode = InputIsolationResultCode.acquired;
  InputIsolationResultCode releaseCode = InputIsolationResultCode.released;
  int acquireCalls = 0;
  int releaseCalls = 0;
  int generation = 0;
  InputIsolationState state = InputIsolationState.released;
  final events = <String>[];

  @override
  InputIsolationCapabilities get isolationCapabilities => capabilities;
  @override
  InputIsolationState get isolationState => state;
  @override
  Stream<InputIsolationStatus> get onIsolation => const Stream.empty();

  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) async {
    acquireCalls++;
    events.add('acquire');
    if (acquireCode != InputIsolationResultCode.acquired) {
      state = InputIsolationState.failed;
      return InputIsolationResult(
        code: acquireCode,
        state: state,
        generation: generation,
        message: 'fake acquire failure',
      );
    }
    state = InputIsolationState.acquired;
    generation++;
    return InputIsolationResult(
      code: InputIsolationResultCode.acquired,
      state: state,
      generation: generation,
    );
  }

  @override
  Future<InputIsolationResult> releaseIsolation({
    Duration timeout = const Duration(seconds: 2),
    int? generation,
  }) async {
    releaseCalls++;
    events.add('release');
    if (releaseCode != InputIsolationResultCode.released) {
      state = InputIsolationState.failed;
      return InputIsolationResult(
        code: releaseCode,
        state: state,
        generation: this.generation,
        message: 'fake release failure',
      );
    }
    state = InputIsolationState.released;
    return InputIsolationResult(
      code: InputIsolationResultCode.released,
      state: state,
      generation: this.generation,
    );
  }
}

class _FakeWindow implements GuideWindowPort {
  final events = <String>[];
  bool failShow = false;

  /// Drawn above the application, which then keeps the screen.
  bool above = false;

  /// [show] draws the menu in the launcher instead.
  bool fallsBack = false;

  @override
  bool visible = false;

  @override
  Future<bool> drawsAboveApplication() async => above;

  @override
  Future<void> show() async {
    events.add('show');
    if (failShow) throw StateError('window unavailable');
    visible = !fallsBack;
  }

  @override
  Future<void> hide() async {
    events.add('hide');
    visible = false;
  }
}

class _FakeCompositor implements CompositorPort {
  final _windows = StreamController<CompositorWindowEvent>.broadcast();

  /// Intentions reçues, une chaîne par appel.
  final commands = <String>[];
  bool closed = false;

  @override
  Stream<CompositorWindowEvent> get onWindow => _windows.stream;

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) async =>
      pids.contains(101)
      ? const CompositorWindow(id: 303, pid: 101, appId: 'demo')
      : null;

  @override
  Future<void> presentApplication(
    int windowId, {
    required bool fullscreen,
  }) async => commands.add('present $windowId fullscreen=$fullscreen');

  @override
  Future<void> adoptApplicationWindow(int windowId) async =>
      commands.add('adoptApplicationWindow $windowId');

  @override
  Future<void> showApplication(int? windowId) async =>
      commands.add('showApplication $windowId');

  /// Number of [showLauncher] calls that fail as if the launcher window were
  /// not mapped yet (gamescope at startup).
  int launcherWindowMissing = 0;

  @override
  Future<void> showLauncher() async {
    if (launcherWindowMissing > 0) {
      launcherWindowMissing--;
      throw const CompositorException('launcher window not found');
    }
    commands.add('showLauncher');
  }

  @override
  Future<void> wakeDisplay() async => commands.add('wakeDisplay');

  @override
  Future<void> close() async {
    closed = true;
    await _windows.close();
  }
}

class _FakeStore implements PausedSessionStore {
  ProcessIdentity? record;
  bool failWrite = false;
  int writes = 0;
  int clears = 0;

  @override
  Future<ProcessIdentity?> read() async => record;

  @override
  Future<void> write(ProcessIdentity value) async {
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

/// A Steam-like launch that waits until [isCancelled] turns true, polling every
/// [pollEvery], then abandons with [ProcessLaunchCancelledException].
class _WaitingProcess extends _FakeProcess {
  _WaitingProcess({this.pollEvery = const Duration(milliseconds: 5)});

  final Duration pollEvery;
  final started = Completer<void>();
  bool? cancelledSeen;

  @override
  Future<ProcessLaunch> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  }) async {
    launches++;
    started.complete();
    while (!(isCancelled?.call() ?? false)) {
      await Future<void>.delayed(pollEvery);
    }
    cancelledSeen = true;
    throw const ProcessLaunchCancelledException();
  }
}

/// `showLauncher()` fails with a [CompositorException] once [gate] completes.
class _GatedTerminate extends _FakeProcess {
  final asked = Completer<void>();
  final gate = Completer<void>();

  @override
  Future<void> terminate(ProcessScope scope, Duration timeout) async {
    asked.complete();
    await gate.future;
    await super.terminate(scope, timeout);
  }
}

class _GatedFailingCompositor extends _FakeCompositor {
  final gate = Completer<void>();
  int attempts = 0;

  @override
  Future<void> showLauncher() async {
    attempts++;
    await gate.future;
    throw const CompositorException('launcher window not found');
  }
}

AppController _controller(
  _FakeProcess process,
  _FakeCompositor sway,
  _FakeStore store,
) => AppController(
  compositor: sway,
  options: _options,
  process: process,
  pausedStore: store,
);

class _GatedWindow extends _FakeWindow {
  final gate = Completer<void>();
  bool failHide = false;

  @override
  Future<void> show() async {
    await super.show();
    await gate.future;
  }

  @override
  Future<void> hide() async {
    await super.hide();
    if (failHide) throw StateError('hide failed');
  }
}

class _LateWindowCompositor extends _FakeCompositor {
  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) async => null;

  void emitWindow() => _windows.add(
    const CompositorWindowEvent(
      CompositorWindowChange.opened,
      CompositorWindow(id: 303, pid: 101, appId: 'demo'),
    ),
  );
}

AppController _guided(
  _FakeProcess process,
  _FakeStore store,
  _FakeIsolation isolation,
  _FakeWindow window, {
  _FakeCompositor? compositor,
}) => AppController(
  compositor: compositor ?? _FakeCompositor(),
  options: _options,
  process: process,
  pausedStore: store,
  inputIsolation: isolation,
  guideWindow: window,
);

class _FpsDisplay extends UnsupportedDisplayPerf {
  int fps = 0;

  @override
  Future<DisplayPerfState> read() async => DisplayPerfState(fpsLimit: fps);
  @override
  Future<void> setFpsLimit(int value) async => fps = value;
}

void main() {
  test('the game keeps its perf profile after a Guide pause; the launcher '
      'gets the global one back', () async {
    final controller = _guided(
      _FakeProcess(),
      _FakeStore(),
      _FakeIsolation(),
      _FakeWindow(),
    );
    final display = _FpsDisplay();
    final input = ManualInputService();
    await input.start([]);
    final container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(controller),
        compositorWarningProvider.overrideWithValue(null),
        displayPerfPortProvider.overrideWithValue(display),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await input.dispose();
      await controller.dispose();
    });
    await container
        .read(perfProfilesProvider.notifier)
        .setApp(_entry.id, const GamePerfProfile(fpsLimit: 30));
    container.read(shellControllerProvider);

    await controller.launch(_entry);
    await pumpEventQueue();
    expect(display.fps, 30);

    await controller.handleGuide();
    await pumpEventQueue();
    await controller.returnToSession();
    await pumpEventQueue();
    expect(display.fps, 30, reason: 'back in the game');

    await controller.handleGuide();
    await pumpEventQueue();
    await controller.retainSessionAtLauncher();
    await pumpEventQueue();
    expect(display.fps, 0, reason: 'retained game, at the home');

    await controller.returnToSession();
    await pumpEventQueue();
    expect(display.fps, 30, reason: 'the retained game is back');

    await controller.closeActive();
    await pumpEventQueue();
    expect(display.fps, 0);
  });

  test('reserves the session before awaiting spawn', () async {
    final process = _FakeProcess();
    final sway = _FakeCompositor();
    final store = _FakeStore();
    final controller = _controller(process, sway, store);
    addTearDown(controller.dispose);

    await Future.wait([controller.launch(_entry), controller.launch(_entry)]);

    expect(process.launches, 1);
    expect(controller.state, LifecycleState.running);
    expect(sway.commands, hasLength(1));
  });

  test('the launch veil: from the press, kept while running, dropped at '
      'the launcher', () async {
    final process = _FakeProcess();
    final controller = _controller(process, _FakeCompositor(), _FakeStore());
    addTearDown(controller.dispose);
    final seen = <bool>[];
    controller.onState.listen((_) => seen.add(controller.snapshot.launching));

    final launch = controller.launch(_entry);
    // Spawn not answered yet (a Steam client starting): already veiled.
    expect(controller.snapshot.launching, isTrue);
    expect(controller.snapshot.title, _entry.title);
    expect(controller.snapshot, isA<PendingLaunch>());
    await launch;
    expect(controller.state, LifecycleState.running);
    expect(controller.snapshot.launching, isTrue);
    expect(seen.first, isTrue);

    await controller.closeActive();
    expect(controller.snapshot.launching, isFalse);
    expect(controller.snapshot, const NoSession());
  });

  test('startup presents the launcher once its window exists', () async {
    final sway = _FakeCompositor()..launcherWindowMissing = 2;
    final controller = _controller(_FakeProcess(), sway, _FakeStore());
    addTearDown(controller.dispose);

    await controller.presentLauncher(retryEvery: Duration.zero);

    expect(sway.commands, ['showLauncher']);
  });

  test('startup gives up and reports when the window never appears', () async {
    final sway = _FakeCompositor()..launcherWindowMissing = 1 << 30;
    final controller = _controller(_FakeProcess(), sway, _FakeStore());
    addTearDown(controller.dispose);
    final errors = <LifecycleError>[];
    controller.onError.listen(errors.add);

    await controller.presentLauncher(
      timeout: const Duration(milliseconds: 20),
      retryEvery: const Duration(milliseconds: 5),
    );
    await pumpEventQueue();

    expect(sway.commands, isEmpty);
    expect(errors.single.kind, LifecycleErrorKind.homeUnavailable);
  });

  test('startup leaves the screen to a running session', () async {
    final sway = _FakeCompositor();
    final controller = _controller(_FakeProcess(), sway, _FakeStore());
    addTearDown(controller.dispose);
    await controller.launch(_entry);
    sway.commands.clear();

    await controller.presentLauncher(retryEvery: Duration.zero);

    expect(sway.commands, isEmpty);
  });

  test('close is idempotent and publishes stopped', () async {
    final process = _FakeProcess();
    final sway = _FakeCompositor();
    final controller = _controller(process, sway, _FakeStore());
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    await Future.wait([controller.closeActive(), controller.closeActive()]);

    expect(controller.active, isNull);
    expect(controller.state, LifecycleState.stopped);
    expect(process.events, ['terminate']);
  });

  test(
    'closeActive failing at showLauncher does not terminate twice',
    () async {
      final process = _FakeProcess();
      final sway = _FakeCompositor();
      final controller = _controller(process, sway, _FakeStore());
      addTearDown(controller.dispose);
      final errors = <LifecycleError>[];
      final signals = <ControllerSignal>[];
      controller.onError.listen(errors.add);
      controller.onSignal.listen(signals.add);

      await controller.launch(_entry);
      final guideStatesOnStopped = <GuideSessionState>[];
      controller.onState.listen((s) {
        if (s == LifecycleState.stopped) {
          guideStatesOnStopped.add(controller.guideState);
        }
      });
      sway.launcherWindowMissing = 1;
      final closed = await controller.closeActive();
      await pumpEventQueue();

      expect(closed, isFalse);
      expect(process.events, ['terminate']);
      expect(controller.active, isNull);
      expect(controller.state, LifecycleState.stopped);
      expect(guideStatesOnStopped, [GuideSessionState.closed]);
      expect(errors.single.kind, LifecycleErrorKind.closeFailed);
      expect(signals.last, ControllerSignal.error);
    },
  );

  test(
    'closeActive teardown failure with Guide open clears guideState before emitting terminal states',
    () async {
      final process = _FakeProcess();
      final sway = _FakeCompositor();
      final isolation = _FakeIsolation();
      final window = _FakeWindow();
      final controller = AppController(
        compositor: sway,
        options: _options,
        process: process,
        pausedStore: _FakeStore(),
        inputIsolation: isolation,
        guideWindow: window,
      );
      addTearDown(controller.dispose);
      final seen = <(LifecycleState, GuideSessionState)>[];
      controller.onState.listen((s) {
        if (s.isTerminal) {
          seen.add((s, controller.guideState));
        }
      });

      await controller.launch(_entry);
      await controller.handleGuide();
      expect(controller.guideState, GuideSessionState.open);

      sway.launcherWindowMissing = 1;
      final closed = await controller.closeActive();
      await pumpEventQueue();

      expect(closed, isFalse);
      expect(seen, isNotEmpty);
      for (final (state, guide) in seen) {
        expect(
          guide,
          GuideSessionState.closed,
          reason: 'terminal state $state carried stale guideState $guide',
        );
      }
    },
  );

  test(
    'non-closeActive failure with Guide open clears guideState before emitting failed',
    () async {
      final process = _FakeProcess();
      final sway = _FakeCompositor();
      final isolation = _FakeIsolation();
      final window = _GatedWindow()..gate.complete();
      final controller = AppController(
        compositor: sway,
        options: _options,
        process: process,
        pausedStore: _FakeStore(),
        inputIsolation: isolation,
        guideWindow: window,
      );
      addTearDown(controller.dispose);
      final seen = <(LifecycleState, GuideSessionState)>[];
      controller.onState.listen((s) {
        if (s == LifecycleState.failed || s.isTerminal) {
          seen.add((s, controller.guideState));
        }
      });

      await controller.launch(_entry);
      await controller.handleGuide();
      expect(controller.guideState, GuideSessionState.open);

      // Force returnToSession() into _failReturn() -> _failActive() while
      // Guide is still open (hide throws and process is gone).
      window.failHide = true;
      process.alive = false;
      await controller.returnToSession();
      await pumpEventQueue();

      expect(seen.map((e) => e.$1), contains(LifecycleState.failed));
      for (final (state, guide) in seen) {
        expect(
          guide,
          GuideSessionState.closed,
          reason: 'state $state carried stale guideState $guide',
        );
      }
    },
  );

  test(
    'pause failing after SIGSTOP wakes the process before terminate',
    () async {
      final process = _FakeProcess();
      final sway = _FakeCompositor();
      final store = _FakeStore();
      final controller = _controller(process, sway, store);
      addTearDown(controller.dispose);

      await controller.launch(_entry);
      sway.launcherWindowMissing = 1;
      await controller.pause();
      await pumpEventQueue();

      expect(process.events, ['stop', 'continue', 'terminate']);
      expect(store.record, isNull);
      expect(controller.active, isNull);
      expect(controller.state, LifecycleState.stopped);
    },
  );

  test('leader exit keeps tracking live descendants', () async {
    final process = _FakeProcess();
    final controller = _controller(process, _FakeCompositor(), _FakeStore());
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    process.exitLeader();
    await pumpEventQueue();
    expect(controller.active, isNotNull);
    process
      ..alive = false
      ..groupGone.complete();
    await pumpEventQueue();
    expect(controller.state, LifecycleState.stopped);
    expect(controller.active, isNull);
  });

  test(
    'stale recovery identity clears the record and never receives SIGCONT',
    () async {
      final process = _StaleIdentityProcess();
      final sway = _FakeCompositor();
      final store = _FakeStore()
        ..record = const ProcessIdentity(
          pid: 101,
          scope: ProcessScope.group(202),
          startTimeTicks: 12,
        );
      final errors = <LifecycleError>[];
      final controller = _controller(process, sway, store);
      controller.onError.listen(errors.add);
      addTearDown(controller.dispose);

      await controller.recoverOrphans();
      await pumpEventQueue();

      expect(process.events, isEmpty);
      expect(store.record, isNull);
      expect(errors, hasLength(1));

      // Subsequent boot finds no stale record and emits no duplicate toast.
      await controller.recoverOrphans();
      await pumpEventQueue();
      expect(errors, hasLength(1));
    },
  );

  test('persistence failure prevents SIGSTOP', () async {
    final process = _FakeProcess();
    final sway = _FakeCompositor();
    final store = _FakeStore()..failWrite = true;
    final controller = _controller(process, sway, store);
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    await controller.pause();

    expect(process.events, ['terminate']);
    expect(controller.active, isNull);
    expect(controller.state, LifecycleState.stopped);
  });

  test('Guide does nothing when no application is active', () async {
    final isolation = _FakeIsolation();
    final window = _FakeWindow();
    final controller = AppController(
      compositor: _FakeCompositor(),
      options: _options,
      process: _FakeProcess(),
      pausedStore: _FakeStore(),
      inputIsolation: isolation,
      guideWindow: window,
    );
    addTearDown(controller.dispose);

    await controller.handleGuide();
    await controller.openGuideMenu();

    expect(controller.hasActive, isFalse);
    expect(controller.guideState, GuideSessionState.closed);
    expect(isolation.events, isEmpty);
    expect(window.events, isEmpty);
  });

  test(
    'Guide acquires isolation before pausing and showing the menu',
    () async {
      final process = _FakeProcess();
      final isolation = _FakeIsolation();
      final window = _FakeWindow();
      final controller = AppController(
        compositor: _FakeCompositor(),
        options: _options,
        process: process,
        pausedStore: _FakeStore(),
        inputIsolation: isolation,
        guideWindow: window,
      );
      addTearDown(controller.dispose);
      await controller.launch(_entry);

      await controller.handleGuide();

      expect(isolation.events, ['acquire']);
      expect(process.events, ['stop']);
      expect(window.events, ['show']);
      expect(controller.state, LifecycleState.paused);
      expect(controller.guideState, GuideSessionState.open);

      await controller.returnToSession();
      expect(window.events, ['show', 'hide']);
      expect(isolation.events, ['acquire', 'release']);
      expect(process.events, ['stop', 'continue']);
      expect(controller.state, LifecycleState.running);
      expect(controller.guideState, GuideSessionState.closed);
    },
  );

  test('local session can return home without closing or resuming', () async {
    final process = _FakeProcess();
    final isolation = _FakeIsolation();
    final controller = AppController(
      compositor: _FakeCompositor(),
      options: _options,
      process: process,
      pausedStore: _FakeStore(),
      inputIsolation: isolation,
    );
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    await controller.openGuideMenu();
    await controller.retainSessionAtLauncher();

    expect(controller.state, LifecycleState.paused);
    expect(controller.guideState, GuideSessionState.retained);
    expect(process.events, ['stop']);
    expect(isolation.releaseCalls, 0);

    await controller.returnToSession();
    expect(controller.state, LifecycleState.running);
    expect(process.events, ['stop', 'continue']);
  });

  group('a Guide window drawn above the application', () {
    late _FakeProcess process;
    late _FakeCompositor compositor;
    late _FakeWindow window;
    late AppController controller;

    setUp(() async {
      process = _FakeProcess();
      compositor = _FakeCompositor();
      window = _FakeWindow()..above = true;
      controller = AppController(
        compositor: compositor,
        options: _options,
        process: process,
        pausedStore: _FakeStore(),
        inputIsolation: _FakeIsolation(),
        guideWindow: window,
      );
      addTearDown(controller.dispose);
      await controller.launch(_entry);
    });

    int launcherShown() =>
        compositor.commands.where((c) => c == 'showLauncher').length;

    test('the frozen game stays on screen under the menu', () async {
      await controller.openGuideMenu();
      expect(controller.state, LifecycleState.paused);
      expect(controller.guideState, GuideSessionState.open);
      expect(process.events, ['stop']);
      expect(window.visible, isTrue);
      expect(launcherShown(), 0);
      expect(controller.snapshot.applicationInFront, isTrue);

      await controller.returnToSession();
      expect(controller.state, LifecycleState.running);
      expect(process.events, ['stop', 'continue']);
      expect(launcherShown(), 0);
    });

    test(
      'Home brings the launcher back, and the menu then stays there',
      () async {
        await controller.openGuideMenu();
        await controller.retainSessionAtLauncher();
        expect(window.visible, isFalse);
        expect(launcherShown(), 1);
        expect(controller.snapshot.applicationInFront, isFalse);

        await controller.openGuideMenu();
        expect(controller.snapshot.applicationInFront, isFalse);

        await controller.returnToSession();
        expect(controller.snapshot.applicationInFront, isTrue);
        await controller.openGuideMenu();
        expect(controller.snapshot.applicationInFront, isTrue);
      },
    );

    test(
      'a window that does not come up leaves the menu in the launcher',
      () async {
        window.fallsBack = true;
        await controller.openGuideMenu();
        expect(controller.guideState, GuideSessionState.open);
        expect(launcherShown(), 1);
        expect(controller.snapshot.applicationInFront, isFalse);
      },
    );
  });

  test(
    'A realtime client opens Guide without SIGSTOP and keeps isolation while retained',
    () async {
      const entry = CatalogApplicationAdapter(
        namespace: 'local',
        sourceId: 'stream-client',
        title: 'Remote Game',
        source: CatalogSource(kind: CatalogSourceKind.manual),
        launchSpec: ApplicationLaunchSpec(
          executable: 'stream-client',
          profile: AppProfile.realtime,
          guideAction: GuideAction.openMenu,
        ),
      );
      final process = _FakeProcess();
      final isolation = _FakeIsolation();
      final sway = _FakeCompositor();
      final controller = AppController(
        compositor: sway,
        options: _options,
        process: process,
        pausedStore: _FakeStore(),
        inputIsolation: isolation,
      );
      addTearDown(controller.dispose);
      await controller.launch(entry);

      await controller.handleGuide();
      expect(process.events, isEmpty);
      expect(isolation.events, [
        'acquire',
      ], reason: 'Realtime Guide must not pause or reacquire input');
      expect(
        sway.commands.where((command) => command == 'showLauncher'),
        isEmpty,
      );
      expect(controller.state, LifecycleState.running);
      expect(controller.guideState, GuideSessionState.open);
      expect(isolation.acquireCalls, 1);

      await controller.retainSessionAtLauncher();
      expect(controller.guideState, GuideSessionState.retained);
      expect(isolation.releaseCalls, 0);

      await controller.openGuideMenu();
      expect(controller.guideState, GuideSessionState.open);
      expect(isolation.acquireCalls, 1);

      await controller.returnToSession();
      expect(process.events, isEmpty);
      expect(isolation.releaseCalls, 1);
      expect(controller.guideState, GuideSessionState.closed);
    },
  );

  test(
    'isolation or presentation failure never exposes an interactive menu',
    () async {
      final process = _FakeProcess();
      final isolation = _FakeIsolation()
        ..acquireCode = InputIsolationResultCode.unsupported;
      final window = _FakeWindow();
      final controller = AppController(
        compositor: _FakeCompositor(),
        options: _options,
        process: process,
        pausedStore: _FakeStore(),
        inputIsolation: isolation,
        guideWindow: window,
      );
      addTearDown(controller.dispose);
      await controller.launch(_entry);

      await controller.openGuideMenu();
      expect(process.events, isEmpty);
      expect(window.events, isEmpty);
      expect(controller.guideState, GuideSessionState.error);

      final secondWindow = _FakeWindow()..failShow = true;
      final secondController = AppController(
        compositor: _FakeCompositor(),
        options: _options,
        process: _FakeProcess(),
        pausedStore: _FakeStore(),
        inputIsolation: _FakeIsolation(),
        guideWindow: secondWindow,
      );
      addTearDown(secondController.dispose);
      await secondController.launch(_entry);
      await secondController.openGuideMenu();
      expect(secondController.guideState, GuideSessionState.error);
      expect(secondController.active, isNotNull);
      expect(secondController.state, LifecycleState.running);
    },
  );

  test(
    'the quick menu isolates input and shows the window, never pausing',
    () async {
      final process = _FakeProcess();
      final isolation = _ForegroundIsolation();
      final window = _FakeWindow();
      final controller = AppController(
        compositor: _FakeCompositor(),
        options: _options,
        process: process,
        pausedStore: _FakeStore(),
        inputIsolation: isolation,
        guideWindow: window,
      );
      addTearDown(controller.dispose);
      await controller.launch(_entry);
      await Future<void>.delayed(Duration.zero);
      expect(isolation.foreground, [true]);

      expect(await controller.openQuickMenu(), isTrue);
      expect(controller.quickMenuOpen, isTrue);
      expect(isolation.events, ['acquire']);
      expect(window.events, ['show']);
      expect(process.events, isEmpty, reason: 'no SIGSTOP');
      expect(controller.state, LifecycleState.running);
      expect(controller.guideState, GuideSessionState.closed);
      expect(await controller.openQuickMenu(), isFalse);

      await controller.closeQuickMenu();
      expect(window.events, ['show', 'hide']);
      expect(isolation.events, ['acquire', 'release']);
      expect(process.events, isEmpty);
      expect(controller.quickMenuOpen, isFalse);
    },
  );

  group('Guide menu through the shell', () {
    late _FakeProcess process;
    late _FakeIsolation isolation;
    late _FakeWindow window;
    late AppController controller;
    late ProviderContainer container;
    late ManualInputService input;
    final binding = Binding.defaultGuide;

    Future<ShellController> run() async {
      process = _FakeProcess();
      isolation = _FakeIsolation();
      window = _FakeWindow();
      input = ManualInputService();
      await input.start([binding]);
      controller = AppController(
        compositor: _FakeCompositor(),
        options: _options,
        process: process,
        pausedStore: _FakeStore(),
        inputIsolation: isolation,
        guideWindow: window,
      );
      container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(controller),
          compositorWarningProvider.overrideWithValue(null),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await controller.dispose();
        await input.dispose();
      });
      final shell = container.read(shellControllerProvider.notifier);
      await controller.launch(_entry);
      await pumpEventQueue();
      return shell;
    }

    test('switching from the open menu closes, then launches', () async {
      final shell = await run();
      await controller.openGuideMenu();
      await pumpEventQueue();
      expect(container.read(overlayProvider), OverlayChoice.resume);
      final target = controller.active!.entry;
      // The second launch of the fake needs a fresh, live process.
      process
        ..alive = true
        ..events.clear();
      window.events.clear();
      final releases = isolation.releaseCalls;
      container
          .read(modalProvider.notifier)
          .show(SessionSwitchState(running: target, target: target));
      shell.navigate(NavKey.down);
      shell.navigate(NavKey.a);
      await pumpEventQueue();

      expect(window.events, contains('hide'));
      expect(isolation.releaseCalls, greaterThan(releases));
      expect(isolation.state, InputIsolationState.released);
      expect(process.events, ['continue', 'terminate']);
      expect(process.launches, 2);
      expect(container.read(modalProvider), isNull);
      expect(container.read(overlayProvider), isNull);
    });

    test('Guide over the quick menu goes straight to the menu', () async {
      final shell = await run();
      shell.navigate(NavKey.quickMenu);
      await pumpEventQueue();
      expect(controller.quickMenuOpen, isTrue);
      window.events.clear();

      input.sendBinding(binding);
      await pumpEventQueue();

      expect(controller.quickMenuOpen, isFalse);
      expect(controller.guideState, GuideSessionState.open);
      expect(container.read(modalProvider), isNull);
      expect(container.read(overlayProvider), OverlayChoice.resume);
      // Never back to the game on the way.
      expect(window.events, ['show']);
      expect(isolation.releaseCalls, 0);

      // Quick menu above the Guide, then closed: the window stays.
      shell.navigate(NavKey.quickMenu);
      await pumpEventQueue();
      shell.navigate(NavKey.b);
      await pumpEventQueue();
      expect(window.events, ['show']);
      expect(isolation.releaseCalls, 0);
      expect(container.read(overlayProvider), OverlayChoice.resume);
    });
  });

  test('close pressed during Guide opening runs right after it', () async {
    final process = _FakeProcess();
    final window = _GatedWindow();
    final controller = _guided(process, _FakeStore(), _FakeIsolation(), window);
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    final open = controller.openGuideMenu();
    await pumpEventQueue();
    final close = controller.closeActive();
    window.gate.complete();
    await Future.wait([open, close]);

    expect(process.events, contains('terminate'));
    expect(controller.hasActive, isFalse);
  });

  test('pause failure clears the record and fails, from Guide', () async {
    final process = _FakeProcess()..stopSucceeds = false;
    final store = _FakeStore();
    final isolation = _FakeIsolation();
    final controller = _guided(process, store, isolation, _FakeWindow());
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    await controller.openGuideMenu();

    expect(store.record, isNull);
    expect(store.clears, greaterThan(0));
    expect(controller.hasActive, isFalse);
  });

  test('pause failure clears the record and fails, from pause()', () async {
    final process = _FakeProcess()..stopSucceeds = false;
    final store = _FakeStore();
    final controller = _controller(process, _FakeCompositor(), store);
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    await controller.pause();

    expect(store.record, isNull);
    expect(controller.hasActive, isFalse);
  });

  test('a failing hide never prevents isolation release and reset', () async {
    final process = _FakeProcess()..stopSucceeds = false;
    final isolation = _FakeIsolation();
    final window = _GatedWindow()..failHide = true;
    final controller = _guided(process, _FakeStore(), isolation, window);
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    await controller.openGuideMenu();

    expect(isolation.releaseCalls, 1);
    expect(controller.hasActive, isFalse);
  });

  test('a later window of the application group is adopted, a foreign one '
      'is not', () async {
    final process = _FakeProcess();
    final compositor = _FakeCompositor();
    final controller = AppController(
      compositor: compositor,
      options: _options,
      process: process,
      pausedStore: _FakeStore(),
      inputIsolation: _FakeIsolation(),
    );
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    // An AppImage frontend (window 303) starts the real game (window 404).
    compositor._windows
      ..add(
        const CompositorWindowEvent(
          CompositorWindowChange.opened,
          CompositorWindow(id: 404, pid: 101),
        ),
      )
      ..add(
        const CompositorWindowEvent(
          CompositorWindowChange.opened,
          CompositorWindow(id: 505, pid: 7),
        ),
      );
    await Future<void>.delayed(Duration.zero);
    expect(compositor.commands, contains('adoptApplicationWindow 404'));
    expect(compositor.commands, isNot(contains('adoptApplicationWindow 505')));

    // Returning from the Guide shows the adopted window.
    await controller.openGuideMenu();
    await controller.returnToSession();
    expect(compositor.commands.last, 'showApplication 404');
  });

  test(
    'a window event resolves startup without waiting for the poll',
    () async {
      final process = _FakeProcess();
      final sway = _LateWindowCompositor();
      final controller = AppController(
        compositor: sway,
        options: const LifecycleOptions(
          launchTimeout: Duration(seconds: 5),
          closeTimeout: Duration(milliseconds: 100),
        ),
        process: process,
        pausedStore: _FakeStore(),
      );
      addTearDown(controller.dispose);

      final sw = Stopwatch()..start();
      final launch = controller.launch(_entry);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      sway.emitWindow();
      await launch;

      expect(controller.state, LifecycleState.running);
      expect(sw.elapsedMilliseconds, lessThan(140));
    },
  );

  test('dispose while a session closes lets the close finish', () async {
    final process = _GatedTerminate();
    final controller = _controller(process, _FakeCompositor(), _FakeStore());
    await controller.launch(_entry);
    final closing = controller.closeActive();
    await process.asked.future;
    await controller.dispose();
    process.gate.complete();
    await closing;
    expect(controller.hasActive, isFalse);
  });

  test('dispose during a failing showLauncher() ends presentLauncher() '
      'without emitting on the closed error stream (A1)', () async {
    final sway = _GatedFailingCompositor();
    final controller = _controller(_FakeProcess(), sway, _FakeStore());
    final errors = <LifecycleError>[];
    controller.onError.listen(errors.add);

    final present = controller.presentLauncher(
      retryEvery: const Duration(milliseconds: 1),
    );
    await pumpEventQueue();
    expect(sway.attempts, 1);

    final disposing = controller.dispose();
    sway.gate.complete();
    await Future.wait([present, disposing]).timeout(const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    expect(sway.attempts, 1, reason: 'the loop must not retry after dispose');
    expect(errors, isEmpty);
  });

  test('presentLauncher() stops polling once disposed (A1)', () async {
    final sway = _FakeCompositor()..launcherWindowMissing = 1 << 30;
    final controller = _controller(_FakeProcess(), sway, _FakeStore());
    final present = controller.presentLauncher(
      retryEvery: const Duration(milliseconds: 1),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await controller.dispose();
    await present.timeout(const Duration(seconds: 2));

    final left = sway.launcherWindowMissing;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(sway.launcherWindowMissing, left);
  });

  test('a failed Guide opening publishes the error state and drops the '
      'launch veil (A2)', () async {
    final window = _FakeWindow()..failShow = true;
    final controller = _guided(
      _FakeProcess(),
      _FakeStore(),
      _FakeIsolation(),
      window,
    );
    addTearDown(controller.dispose);
    await controller.launch(_entry);
    final seen = <GuideSessionState>[];
    controller.onState.listen(
      (_) => seen.add((controller.snapshot as FollowedSession).guideState),
    );

    await controller.openGuideMenu();
    await pumpEventQueue();

    expect(seen, contains(GuideSessionState.error));
    expect(
      (controller.snapshot as FollowedSession).guideState,
      GuideSessionState.error,
    );
    expect(controller.snapshot.launching, isFalse);
    expect(controller.state, LifecycleState.running);
  });

  test('reading the snapshot never changes the veil (A2)', () async {
    final controller = _controller(
      _FakeProcess(),
      _FakeCompositor(),
      _FakeStore(),
    );
    addTearDown(controller.dispose);
    await controller.launch(_entry);

    expect(controller.snapshot.launching, isTrue);
    expect(controller.snapshot.launching, isTrue);
  });

  test('dispose cancels a Steam launch that is still waiting (B5)', () async {
    final process = _WaitingProcess();
    final controller = _controller(process, _FakeCompositor(), _FakeStore());
    final errors = <LifecycleError>[];
    controller.onError.listen(errors.add);

    final launch = controller.launch(_entry);
    await process.started.future;
    expect(controller.snapshot.launching, isTrue);
    expect(controller.snapshot.applicationId, _entry.id);

    await controller.dispose();
    await launch.timeout(const Duration(seconds: 2));

    expect(process.cancelledSeen, isTrue);
    expect(controller.hasActive, isFalse);
    expect(controller.snapshot.launching, isFalse);
    expect(errors, isEmpty, reason: 'a cancellation is not a failure');
  });

  test('a cancelled launch only noticed after dispose finished stays quiet '
      '(B5)', () async {
    final process = _WaitingProcess(
      pollEvery: const Duration(milliseconds: 60),
    );
    final controller = _controller(process, _FakeCompositor(), _FakeStore());

    final launch = controller.launch(_entry);
    await process.started.future;
    await controller.dispose();

    await launch.timeout(const Duration(seconds: 2));
    expect(process.cancelledSeen, isTrue);
  });

  test(
    'the controller hands a live isCancelled to the process port (B5)',
    () async {
      bool Function()? probe;
      final process = _ProbeProcess((cancelled) => probe = cancelled);
      final controller = _controller(process, _FakeCompositor(), _FakeStore());
      await controller.launch(_entry);

      expect(probe, isNotNull);
      expect(probe!(), isFalse);
      await controller.dispose();
      expect(probe!(), isTrue);
    },
  );

  test('B cancels a launch still waiting for its process', () async {
    final process = _WaitingProcess();
    final controller = _controller(process, _FakeCompositor(), _FakeStore());
    addTearDown(controller.dispose);
    final signals = <ControllerSignal>[];
    controller.onSignal.listen(signals.add);
    final launch = controller.launch(_entry);
    await process.started.future;

    expect(controller.hasPendingLaunch, isTrue);
    controller.cancelPendingLaunch();
    await launch.timeout(const Duration(seconds: 2));

    expect(process.cancelledSeen, isTrue);
    expect(controller.hasPendingLaunch, isFalse);
    expect(controller.snapshot.launching, isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(signals.last, ControllerSignal.home);
  });

  Future<List<LifecycleError>> errorsOf(
    _FakeProcess process,
    Future<void> Function(AppController controller) act,
  ) async {
    final controller = _controller(process, _FakeCompositor(), _FakeStore());
    addTearDown(controller.dispose);
    final errors = <LifecycleError>[];
    controller.onError.listen(errors.add);
    await act(controller);
    await pumpEventQueue();
    return errors;
  }

  test('a second A during a start is silent', () async {
    final process = _WaitingProcess();
    final errors = await errorsOf(process, (controller) async {
      final launch = controller.launch(_entry);
      await process.started.future;
      await controller.launch(_entry);
      controller.cancelPendingLaunch();
      await launch;
    });
    expect(errors, isEmpty);
  });

  test('a launch over a running application says so', () async {
    final errors = await errorsOf(_FakeProcess(), (controller) async {
      await controller.launch(_entry);
      await controller.launch(_entry);
    });
    expect(errors, [const LifecycleError(LifecycleErrorKind.alreadyRunning)]);
  });

  for (final (name, thrown, kind) in [
    ('a spawn failure', StateError('boom'), LifecycleErrorKind.launchFailed),
    (
      'Steam on the desktop',
      const ProcessLaunchException(ProcessLaunchFailure.steamElsewhere),
      LifecycleErrorKind.steamElsewhere,
    ),
    (
      'Steam not starting the game',
      const ProcessLaunchException(ProcessLaunchFailure.steamNotStarted),
      LifecycleErrorKind.steamNotStarted,
    ),
  ]) {
    test('$name is published as a typed error', () async {
      final errors = await errorsOf(
        _ProbeProcess(
          (_) => Error.throwWithStackTrace(thrown, StackTrace.current),
        ),
        (controller) => controller.launch(_entry),
      );
      expect(errors, [LifecycleError(kind, title: _entry.title)]);
    });
  }

  test('the quick menu needs a running application', () async {
    final isolation = _ForegroundIsolation();
    final controller = AppController(
      compositor: _FakeCompositor(),
      options: _options,
      process: _FakeProcess(),
      pausedStore: _FakeStore(),
      inputIsolation: isolation,
      guideWindow: _FakeWindow(),
    );
    addTearDown(controller.dispose);
    expect(await controller.openQuickMenu(), isFalse);
    expect(isolation.events, isEmpty);
  });

  group('B during a start (RG-LAN-06)', () {
    late _GatedTerminate process;
    late AppController controller;
    late List<LifecycleError> errors;
    late List<ControllerSignal> signals;
    late List<LifecycleState> states;

    void start(_FakeCompositor compositor) {
      process = _GatedTerminate();
      controller = _controller(process, compositor, _FakeStore());
      addTearDown(controller.dispose);
      errors = [];
      signals = [];
      states = [];
      controller.onError.listen(errors.add);
      controller.onSignal.listen(signals.add);
      controller.onState.listen(states.add);
    }

    Future<void> expectCleanClose() async {
      await pumpEventQueue();
      expect(process.events, ['terminate']);
      expect(controller.hasActive, isFalse);
      expect(errors, isEmpty);
      expect(states, isNot(contains(LifecycleState.running)));
      expect(signals.where((s) => s == ControllerSignal.home), hasLength(1));
      expect(signals, isNot(contains(ControllerSignal.error)));
      // The next launch is accepted.
      process.alive = true;
      final again = controller.launch(_entry);
      expect(controller.hasPendingLaunch, isTrue);
      await pumpEventQueue();
      expect(process.launches, 2);
      await controller.closeActive();
      await again;
    }

    test('closes while the window is awaited', () async {
      final compositor = _LateWindowCompositor();
      start(compositor);
      final launch = controller.launch(_entry);
      await pumpEventQueue();
      expect(controller.state, LifecycleState.starting);

      final close = controller.closeActive();
      await pumpEventQueue();
      expect(controller.state, LifecycleState.stopping);
      await controller.closeActive(); // already stopping: no-op
      // The launch notices the end of the leader while terminate still runs.
      process.exitLeader();
      await launch;
      process.gate.complete();
      await close;

      await expectCleanClose();
    });

    for (final (name, presentFails) in [('succeeds', false), ('fails', true)]) {
      test('closes while the window is presented, which $name during '
          'terminate', () async {
        final compositor = _GatedPresentCompositor()..fail = presentFails;
        start(compositor);
        final launch = controller.launch(_entry);
        await pumpEventQueue();

        final close = controller.closeActive();
        await pumpEventQueue();
        expect(controller.state, LifecycleState.stopping);
        compositor.gate.complete();
        await launch;
        expect(controller.state, LifecycleState.stopping);
        process.gate.complete();
        await close;

        await expectCleanClose();
      });
    }

    test('a presentation ending after the close leaves the launcher on '
        'screen', () async {
      final compositor = _GatedPresentCompositor();
      start(compositor);
      process.gate.complete();
      final launch = controller.launch(_entry);
      await pumpEventQueue();
      await controller.closeActive();
      compositor.gate.complete();
      await launch;

      expect(compositor.commands.last, 'showLauncher');
      await expectCleanClose();
    });
  });

  group('a group that exits during a transition is torn down once', () {
    void exit(_FakeProcess process) {
      process.alive = false;
      process.groupGone.complete();
      process.exitLeader();
    }

    int launcherShown(_FakeCompositor compositor) =>
        compositor.commands.where((c) => c == 'showLauncher').length;

    test('while starting', () async {
      final process = _FakeProcess();
      final compositor = _GatedPresentCompositor();
      final controller = _controller(process, compositor, _FakeStore());
      addTearDown(controller.dispose);
      final errors = <LifecycleError>[];
      final signals = <ControllerSignal>[];
      controller.onError.listen(errors.add);
      controller.onSignal.listen(signals.add);
      final launch = controller.launch(_entry);
      await pumpEventQueue();

      exit(process);
      await pumpEventQueue();
      compositor.gate.complete();
      await launch;
      await pumpEventQueue();

      expect(controller.hasActive, isFalse);
      expect(errors, isEmpty);
      expect(signals.where((s) => s == ControllerSignal.home), hasLength(1));
      expect(launcherShown(compositor), 1);
    });

    for (final (name, viaGuide) in [('pause()', false), ('the Guide', true)]) {
      test('while pausing from $name', () async {
        final process = _FakeProcess();
        final compositor = _GatedLauncherCompositor();
        final store = _FakeStore();
        final isolation = _FakeIsolation();
        final window = _FakeWindow();
        final controller = _guided(
          process,
          store,
          isolation,
          window,
          compositor: compositor,
        );
        addTearDown(controller.dispose);
        final signals = <ControllerSignal>[];
        controller.onSignal.listen(signals.add);
        await controller.launch(_entry);

        final pause = viaGuide
            ? controller.openGuideMenu()
            : controller.pause();
        await pumpEventQueue();
        expect(controller.state, LifecycleState.pausing);
        exit(process);
        await pumpEventQueue();
        compositor.gate.complete();
        await pause;
        await pumpEventQueue();

        expect(controller.hasActive, isFalse);
        expect(controller.guideState, GuideSessionState.closed);
        expect(store.record, isNull);
        expect(isolation.state, InputIsolationState.released);
        if (viaGuide) expect(window.events, ['show', 'hide']);
        expect(signals.where((s) => s == ControllerSignal.home), hasLength(1));
        expect(signals.last, ControllerSignal.home);
        // One for the pause, one for the teardown.
        expect(launcherShown(compositor), 2);
      });
    }

    test('while resuming', () async {
      final process = _FakeProcess();
      final compositor = _FakeCompositor();
      final store = _GatedClearStore();
      final isolation = _FakeIsolation();
      final window = _FakeWindow();
      final controller = _guided(
        process,
        store,
        isolation,
        window,
        compositor: compositor,
      );
      addTearDown(controller.dispose);
      final errors = <LifecycleError>[];
      controller.onError.listen(errors.add);
      await controller.launch(_entry);
      await controller.openGuideMenu();

      final back = controller.returnToSession();
      await pumpEventQueue();
      expect(controller.state, LifecycleState.resuming);
      exit(process);
      await pumpEventQueue();
      store.gate.complete();
      await back;
      await pumpEventQueue();

      expect(controller.hasActive, isFalse);
      expect(controller.guideState, GuideSessionState.closed);
      expect(isolation.state, InputIsolationState.released);
      expect(window.events.last, 'hide');
      expect(errors, isEmpty);
      expect(launcherShown(compositor), 2);
    });
  });

  group('Guide while the quick menu is opening', () {
    late _FakeProcess process;
    late _FakeIsolation isolation;
    late _GatedFirstShow window;
    late AppController controller;
    late List<LifecycleError> errors;

    Future<void> start({
      _FakeIsolation? input,
      bool gateShow = false,
      CatalogApplication? entry,
    }) async {
      process = _FakeProcess();
      isolation = input ?? _FakeIsolation();
      window = _GatedFirstShow();
      if (!gateShow) window.gate.complete();
      controller = _guided(process, _FakeStore(), isolation, window);
      addTearDown(controller.dispose);
      errors = [];
      controller.onError.listen(errors.add);
      await controller.launch(entry ?? _entry);
    }

    void expectGuideOpen() {
      expect(controller.guideState, GuideSessionState.open);
      expect(controller.quickMenuOpen, isFalse);
      expect(controller.inputIsolationHeld, isTrue);
      expect(isolation.events, ['acquire']);
      expect(errors, isEmpty);
    }

    test('during the acquisition: one grab, one show', () async {
      final input = _GatedIsolation();
      await start(input: input);
      final quick = controller.openQuickMenu();
      final first = controller.handleGuide();
      final second = controller.handleGuide();
      await pumpEventQueue();
      input.gate.complete();

      expect(await quick, isFalse);
      await Future.wait([first, second]);
      expectGuideOpen();
      expect(window.events, ['show']);
    });

    for (final (name, fails) in [('succeeds', false), ('fails', true)]) {
      test('during a show which $name: the Guide keeps the grab', () async {
        await start(gateShow: true);
        window.failFirst = fails;
        final quick = controller.openQuickMenu();
        await pumpEventQueue();
        final guide = controller.handleGuide();
        await pumpEventQueue();
        window.gate.complete();

        expect(await quick, isFalse);
        await guide;
        expectGuideOpen();
        expect(window.events, isNot(contains('hide')));
      });
    }

    for (final (phase, gateShow) in [('acquiring', false), ('showing', true)]) {
      Future<(Future<bool>, void Function())> opening() async {
        final input = _GatedIsolation();
        if (gateShow) input.gate.complete();
        await start(input: input, gateShow: gateShow);
        final quick = controller.openQuickMenu();
        await pumpEventQueue();
        return (quick, gateShow ? window.gate.complete : input.gate.complete);
      }

      void expectNothingHeld() {
        expect(controller.quickMenuOpen, isFalse);
        expect(isolation.state, InputIsolationState.released);
        expect(window.events.lastOrNull, isNot('show'));
      }

      test('a close while $phase leaves nothing behind', () async {
        final (quick, finish) = await opening();
        final closed = await controller.closeActive();
        expect(closed, isTrue);
        finish();
        expect(await quick, isFalse);
        expectNothingHeld();
      });

      test(
        'closeQuickMenu while $phase cancels cleanly and leaves nothing held',
        () async {
          final (quick, finish) = await opening();
          final closing = controller.closeQuickMenu();
          await pumpEventQueue();
          finish();
          await closing;
          expect(await quick, isFalse);
          expectNothingHeld();
        },
      );

      test('an exit while $phase accepts the next launch', () async {
        final (quick, finish) = await opening();
        process.alive = false;
        process.groupGone.complete();
        process.exitLeader();
        await pumpEventQueue();
        process.alive = true;
        await controller.launch(_entry);
        finish();
        expect(await quick, isFalse);
        expect(process.launches, 2);
        expect(controller.state, LifecycleState.running);
        expectNothingHeld();
      });

      test('a dispose while $phase leaves nothing behind', () async {
        final (quick, finish) = await opening();
        final disposed = controller.dispose();
        await pumpEventQueue();
        finish();
        await disposed;
        expect(await quick, isFalse);
        expectNothingHeld();
      });
    }
  });

  group('closing with the quick menu open hides the window', () {
    CatalogApplication app(GuideAction action) => CatalogApplicationAdapter(
      namespace: 'local',
      sourceId: 'stream-client',
      title: 'Remote Game',
      source: const CatalogSource(kind: CatalogSourceKind.manual),
      launchSpec: ApplicationLaunchSpec(
        executable: 'stream-client',
        guideAction: action,
      ),
    );

    for (final (name, action, close) in [
      (
        'Guide set to close',
        GuideAction.close,
        (AppController c) => c.handleGuide(),
      ),
      (
        'Guide set to disconnect',
        GuideAction.disconnect,
        (AppController c) => c.handleGuide(),
      ),
      (
        'closeActive()',
        GuideAction.close,
        (AppController c) => c.closeActive(),
      ),
    ]) {
      test(name, () async {
        final isolation = _FakeIsolation();
        final window = _FakeWindow();
        final controller = _guided(
          _FakeProcess(),
          _FakeStore(),
          isolation,
          window,
        );
        addTearDown(controller.dispose);
        await controller.launch(app(action));
        expect(await controller.openQuickMenu(), isTrue);

        await close(controller);

        expect(controller.hasActive, isFalse);
        expect(controller.quickMenuOpen, isFalse);
        expect(window.events, ['show', 'hide']);
        expect(isolation.events, ['acquire', 'release']);
      });
    }
  });

  group('a Guide failing over the quick menu hides its window first', () {
    late _FakeProcess process;
    late _FakeIsolation isolation;
    late _LoggingWindow window;
    late _FakeCompositor compositor;
    late AppController controller;
    late List<LifecycleError> errors;

    Future<void> start({
      AppProfile profile = AppProfile.pausable,
      GuideAction action = GuideAction.pauseMenu,
    }) async {
      process = _FakeProcess();
      isolation = _FakeIsolation();
      window = _LoggingWindow(isolation.events);
      compositor = _FakeCompositor();
      controller = _guided(
        process,
        _FakeStore(),
        isolation,
        window,
        compositor: compositor,
      );
      addTearDown(controller.dispose);
      errors = [];
      controller.onError.listen(errors.add);
      await controller.launch(
        CatalogApplicationAdapter(
          namespace: 'local',
          sourceId: 'game',
          title: 'Game',
          source: const CatalogSource(kind: CatalogSourceKind.manual),
          launchSpec: ApplicationLaunchSpec(
            executable: 'game',
            profile: profile,
            guideAction: action,
          ),
        ),
      );
    }

    void expectHiddenThenReleased(List<String> events) {
      expect(isolation.events, events);
      expect(isolation.state, InputIsolationState.released);
      expect(controller.state, LifecycleState.running);
      expect(controller.guideState, GuideSessionState.error);
    }

    test('when its own show() fails', () async {
      await start();
      expect(await controller.openQuickMenu(), isTrue);
      window.failShow = true;

      await controller.handleGuide();

      expectHiddenThenReleased(['acquire', 'show', 'show', 'hide', 'release']);
    });

    test('when the launcher cannot be shown', () async {
      await start(profile: AppProfile.background);
      expect(await controller.openQuickMenu(), isTrue);
      compositor.launcherWindowMissing = 1;

      await controller.handleGuide();

      expectHiddenThenReleased(['acquire', 'show', 'hide', 'release']);
    });

    test('when the quick menu was still opening', () async {
      await start(profile: AppProfile.background);
      window.gate = Completer<void>();
      final quick = controller.openQuickMenu();
      await pumpEventQueue();
      compositor.launcherWindowMissing = 1;
      final guide = controller.handleGuide();
      window.gate!.complete();

      expect(await quick, isFalse);
      await guide;

      expectHiddenThenReleased(['acquire', 'show', 'hide', 'release']);
    });

    for (final (name, action) in [
      ('the Guide menu', GuideAction.pauseMenu),
      ('a retained session', GuideAction.background),
    ]) {
      test('when the grab is lost before $name', () async {
        await start(action: action);
        expect(await controller.openQuickMenu(), isTrue);
        isolation
          ..state = InputIsolationState.failed
          ..acquireCode = InputIsolationResultCode.unsupported;

        await controller.handleGuide();

        expectHiddenThenReleased([
          'acquire',
          'show',
          'acquire',
          'hide',
          'release',
        ]);
      });
    }

    test('and releases even when hide() fails', () async {
      await start(profile: AppProfile.background);
      expect(await controller.openQuickMenu(), isTrue);
      window.failHide = true;
      compositor.launcherWindowMissing = 1;

      await controller.handleGuide();
      await pumpEventQueue();

      expectHiddenThenReleased(['acquire', 'show', 'hide', 'release']);
      expect(
        errors.map((e) => e.kind),
        contains(LifecycleErrorKind.quickMenuStuck),
      );
    });

    test('once when the session fails', () async {
      await start();
      expect(await controller.openQuickMenu(), isTrue);
      process.stopSucceeds = false;

      await controller.handleGuide();

      expect(isolation.events, ['acquire', 'show', 'hide', 'release']);
      expect(controller.hasActive, isFalse);
    });

    test('once when the session exits during the opening', () async {
      await start(profile: AppProfile.background);
      expect(await controller.openQuickMenu(), isTrue);
      final guide = controller.handleGuide();
      process.alive = false;
      process.groupGone.complete();
      process.exitLeader();
      await guide;
      await pumpEventQueue();

      expect(isolation.events.where((e) => e == 'hide'), hasLength(1));
      expect(
        isolation.events.indexOf('hide'),
        lessThan(isolation.events.indexOf('release')),
      );
      expect(isolation.state, InputIsolationState.released);
      expect(controller.hasActive, isFalse);
    });
  });

  group('retaining or returning can fail, or outlive its session', () {
    late _FakeProcess process;
    late _OnceIsolation isolation;
    late _OnceWindow window;
    late _OnceLauncher compositor;
    late _FakeStore store;
    late AppController controller;
    late List<LifecycleError> errors;
    late List<ControllerSignal> signals;

    Future<void> start({
      AppProfile profile = AppProfile.realtime,
      _FakeStore? pausedStore,
    }) async {
      process = _FakeProcess();
      isolation = _OnceIsolation();
      window = _OnceWindow();
      compositor = _OnceLauncher();
      store = pausedStore ?? _FakeStore();
      controller = _guided(
        process,
        store,
        isolation,
        window,
        compositor: compositor,
      );
      addTearDown(controller.dispose);
      errors = [];
      signals = [];
      controller.onError.listen(errors.add);
      await controller.launch(
        CatalogApplicationAdapter(
          namespace: 'local',
          sourceId: 'stream',
          title: 'Stream',
          source: const CatalogSource(kind: CatalogSourceKind.manual),
          launchSpec: ApplicationLaunchSpec(
            executable: 'stream',
            profile: profile,
          ),
        ),
      );
      await pumpEventQueue();
      controller.onSignal.listen(signals.add);
    }

    Future<void> exitApp() async {
      process.alive = false;
      process.groupGone.complete();
      process.exitLeader();
      await pumpEventQueue();
    }

    Iterable<LifecycleErrorKind> kinds() => errors.map((e) => e.kind);

    for (final (name, arm) in [
      ('showLauncher()', () => compositor.failNext = true),
      ('hide()', () => window.failNextHide = true),
    ]) {
      test('gives the input back when $name fails on a running app', () async {
        await start();
        arm();

        await controller.retainSessionAtLauncher();
        await pumpEventQueue();

        expect(isolation.state, InputIsolationState.released);
        expect(controller.state, LifecycleState.running);
        expect(controller.guideState, GuideSessionState.error);
        expect(kinds(), [LifecycleErrorKind.retainFailed]);
        expect(signals, [ControllerSignal.error]);

        await controller.handleGuide();
        expect(controller.guideState, GuideSessionState.open);
      });
    }

    for (final (name, arm) in [
      ('refused', () => isolation.refuseNext = true),
      ('throwing', () => isolation.throwNext = true),
    ]) {
      test('keeps the Guide menu when the release is $name', () async {
        await start();
        compositor.failNext = true;
        arm();

        await controller.retainSessionAtLauncher();
        await pumpEventQueue();

        expect(controller.guideState, GuideSessionState.open);
        expect(window.visible, isTrue);
        expect(isolation.state, isNot(InputIsolationState.released));
        expect(kinds(), contains(LifecycleErrorKind.retainFailed));
        expect(signals, [ControllerSignal.guideMenu]);
      });
    }

    test('leaves a paused application frozen and the input held', () async {
      await start(profile: AppProfile.pausable);
      await controller.openGuideMenu();
      compositor.failNext = true;

      await controller.retainSessionAtLauncher();

      expect(process.events, ['stop']);
      expect(isolation.releaseCalls, 0);
      expect(controller.state, LifecycleState.paused);
      expect(controller.guideState, GuideSessionState.error);
    });

    /// The session is over: nothing of it is left on screen or published.
    void expectNothingLeft({List<LifecycleErrorKind> reported = const []}) {
      expect(controller.hasActive, isFalse);
      expect(controller.guideState, GuideSessionState.closed);
      expect(window.visible, isFalse);
      expect(isolation.state, InputIsolationState.released);
      expect(kinds(), reported);
      expect(signals, [ControllerSignal.home]);
    }

    for (final (name, gate) in [
      (
        'hide()',
        () {
          window.failNextHide = true;
          return window.hideGate = Completer<void>();
        },
      ),
      (
        'showLauncher()',
        () {
          compositor.failNext = true;
          return compositor.gate = Completer<void>();
        },
      ),
      (
        'release()',
        () {
          compositor.failNext = true;
          return isolation.gate = Completer<void>();
        },
      ),
    ]) {
      test('publishes nothing when the app exits during $name', () async {
        await start();
        final held = gate();
        final retain = controller.retainSessionAtLauncher();
        await pumpEventQueue();

        await exitApp();
        held.complete();
        await retain;
        await pumpEventQueue();

        expectNothingLeft();
      });
    }

    test('publishes nothing while the exit teardown still runs', () async {
      final clear = _GatedClearStore();
      await start(pausedStore: clear);
      compositor.failNext = true;
      final held = compositor.gate = Completer<void>();
      final retain = controller.retainSessionAtLauncher();
      await pumpEventQueue();

      await exitApp();
      held.complete();
      await retain;
      clear.gate.complete();
      await pumpEventQueue();

      expectNothingLeft();
    });

    test('does not fail a session whose teardown still runs', () async {
      final clear = _GatedClearStore();
      await start(pausedStore: clear);
      await controller.openGuideMenu();
      await pumpEventQueue();
      signals.clear();
      final held = window.hideGate = Completer<void>();
      final back = controller.returnToSession();
      await pumpEventQueue();

      await exitApp();
      held.complete();
      await pumpEventQueue();
      clear.gate.complete();
      await back;
      await pumpEventQueue();

      expectNothingLeft();
    });

    for (final (name, refused) in [('refused', true), ('accepted', false)]) {
      test('returning: exit during a release that is $name', () async {
        await start();
        await controller.openGuideMenu();
        await pumpEventQueue();
        signals.clear();
        final held = isolation.gate = Completer<void>();
        isolation.refuseNext = refused;
        final back = controller.returnToSession();
        await pumpEventQueue();

        await exitApp();
        held.complete();
        await back;
        await pumpEventQueue();

        // The refusal itself is a fact, reported by the input coordinator.
        expectNothingLeft(
          reported: [if (refused) LifecycleErrorKind.inputStuck],
        );
      });
    }

    test('hides the menu shown again after the session ended', () async {
      await start();
      await controller.openGuideMenu();
      await pumpEventQueue();
      signals.clear();
      isolation.refuseNext = true;
      final held = window.showGate = Completer<void>();
      final back = controller.returnToSession();
      await pumpEventQueue();

      await exitApp();
      held.complete();
      await back;
      await pumpEventQueue();

      expect(window.visible, isFalse);
      expect(controller.guideState, GuideSessionState.closed);
      expect(isolation.state, InputIsolationState.released);
      expect(signals, [ControllerSignal.home]);
    });

    test('publishes no menu for a session ended during its show()', () async {
      await start();
      final held = window.showGate = Completer<void>();
      final open = controller.openGuideMenu();
      await pumpEventQueue();

      await exitApp();
      held.complete();
      await open;
      await pumpEventQueue();

      expect(controller.guideState, GuideSessionState.closed);
      expect(isolation.state, InputIsolationState.released);
      expect(errors, isEmpty);
      expect(signals, [ControllerSignal.home]);
    });
  });
}

class _ForegroundIsolation extends _FakeIsolation
    implements InputForegroundAware {
  final foreground = <bool>[];

  @override
  Future<void> setApplicationForeground({required bool foreground}) async =>
      this.foreground.add(foreground);
}

class _ProbeProcess extends _FakeProcess {
  _ProbeProcess(this.onLaunch);

  final void Function(bool Function() isCancelled) onLaunch;

  @override
  Future<ProcessLaunch> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  }) {
    onLaunch(isCancelled!);
    return super.launch(application, isCancelled: isCancelled);
  }
}

/// `presentApplication()` waits for [gate], then fails when [fail].
class _GatedPresentCompositor extends _FakeCompositor {
  final gate = Completer<void>();
  bool fail = false;

  @override
  Future<void> presentApplication(
    int windowId, {
    required bool fullscreen,
  }) async {
    await gate.future;
    if (fail) throw const CompositorException('window is gone');
    await super.presentApplication(windowId, fullscreen: fullscreen);
  }
}

class _GatedLauncherCompositor extends _FakeCompositor {
  final gate = Completer<void>();

  @override
  Future<void> showLauncher() async {
    await gate.future;
    await super.showLauncher();
  }
}

class _GatedClearStore extends _FakeStore {
  final gate = Completer<void>();

  @override
  Future<void> clear() async {
    await gate.future;
    await super.clear();
  }
}

class _GatedIsolation extends _FakeIsolation {
  final gate = Completer<void>();

  @override
  Future<InputIsolationResult> acquireIsolation({
    InputIsolationRequirements requirements =
        const InputIsolationRequirements(),
    Duration timeout = const Duration(seconds: 2),
  }) async {
    final result = super.acquireIsolation(
      requirements: requirements,
      timeout: timeout,
    );
    await gate.future;
    return result;
  }
}

/// Only the first show() waits for [gate], and fails when [failFirst].
class _GatedFirstShow extends _FakeWindow {
  final gate = Completer<void>();
  bool failFirst = false;

  @override
  Future<void> show() async {
    final first = !events.contains('show');
    await super.show();
    if (!first) return;
    await gate.future;
    if (failFirst) throw StateError('window unavailable');
  }
}

/// Writes into the isolation log, to check the order of hide and release.
class _LoggingWindow extends _FakeWindow {
  _LoggingWindow(this.log);

  final List<String> log;
  Completer<void>? gate;
  bool failHide = false;

  @override
  Future<void> show() async {
    log.add('show');
    await super.show();
    await gate?.future;
  }

  @override
  Future<void> hide() async {
    log.add('hide');
    if (failHide) throw StateError('hide failed');
  }
}

/// One-shot controls, so that the exit teardown is not held or failed too.
class _OnceWindow extends _FakeWindow {
  Completer<void>? showGate;
  Completer<void>? hideGate;
  bool failNextHide = false;

  @override
  Future<void> show() async {
    final gate = showGate;
    showGate = null;
    await gate?.future;
    await super.show();
    visible = true;
  }

  @override
  Future<void> hide() async {
    final gate = hideGate;
    hideGate = null;
    final fail = failNextHide;
    failNextHide = false;
    await gate?.future;
    if (fail) throw StateError('hide failed');
    await super.hide();
    visible = false;
  }
}

class _OnceLauncher extends _FakeCompositor {
  Completer<void>? gate;
  bool failNext = false;

  @override
  Future<void> showLauncher() async {
    final held = gate;
    gate = null;
    final fail = failNext;
    failNext = false;
    await held?.future;
    if (fail) throw const CompositorException('launcher window not found');
    await super.showLauncher();
  }
}

class _OnceIsolation extends _FakeIsolation {
  Completer<void>? gate;
  bool refuseNext = false;
  bool throwNext = false;

  @override
  Future<InputIsolationResult> releaseIsolation({
    Duration timeout = const Duration(seconds: 2),
    int? generation,
  }) async {
    final held = gate;
    gate = null;
    final refuse = refuseNext;
    refuseNext = false;
    final fail = throwNext;
    throwNext = false;
    await held?.future;
    if (fail) throw StateError('release failed');
    if (!refuse) {
      return super.releaseIsolation(timeout: timeout, generation: generation);
    }
    releaseCalls++;
    return InputIsolationResult(
      code: InputIsolationResultCode.timeout,
      state: state,
      generation: this.generation,
    );
  }
}
