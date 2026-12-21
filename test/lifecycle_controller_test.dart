import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';

const _options = LifecycleOptions(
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
  Future<ProcessLaunch> launch(
    CatalogApplication application, {
    bool Function()? isCancelled,
  }) async {
    launches++;
    handle = _FakeProcessHandle(101);
    return ProcessLaunch(process: handle, pid: 101, pgid: 202);
  }

  @override
  bool stopGroup(int pgid, {bool tree = false}) {
    events.add('stop');
    return stopSucceeds;
  }

  @override
  bool continueGroup(int pgid, {bool tree = false}) {
    events.add('continue');
    return continueSucceeds;
  }

  @override
  bool groupAlive(int pgid, {bool tree = false}) {
    if (descendantChecksBeforeExit case final limit?) {
      return _aliveChecks++ < limit;
    }
    return alive;
  }

  void exitLeader() => handle._exit.complete(0);

  @override
  bool pidInGroup(int pid, int pgid, {bool tree = false}) => pid == 101;

  @override
  Set<int> groupPids(int pgid, {bool tree = false}) => {101};
  @override
  Set<int> windowPids(int pgid, {bool tree = false}) => {101};

  @override
  Future<void> terminateGroup(
    int pgid,
    Duration timeout, {
    bool tree = false,
  }) async {
    events.add('terminate');
    alive = false;
  }
}

class _StaleIdentityProcess extends _FakeProcess
    implements ProcessIdentityPort {
  @override
  bool identityMatches(PausedSessionRecord record) => false;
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

  @override
  Future<void> show() async {
    events.add('show');
    if (failShow) throw StateError('window unavailable');
  }

  @override
  Future<void> hide() async => events.add('hide');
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

void main() {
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
    await launch;
    expect(controller.state, LifecycleState.running);
    expect(controller.snapshot.launching, isTrue);
    expect(seen.first, isTrue);

    await controller.closeActive();
    expect(controller.snapshot.launching, isFalse);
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
    final errors = <String>[];
    controller.onError.listen(errors.add);

    await controller.presentLauncher(
      timeout: const Duration(milliseconds: 20),
      retryEvery: const Duration(milliseconds: 5),
    );
    await pumpEventQueue();

    expect(sway.commands, isEmpty);
    expect(errors.single, contains('Could not show the launcher at startup'));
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

  test('leader exit keeps tracking live descendants', () async {
    final process = _FakeProcess()..descendantChecksBeforeExit = 3;
    final controller = _controller(process, _FakeCompositor(), _FakeStore());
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
    final sway = _FakeCompositor();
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

  test(
    'A realtime client opens Guide without SIGSTOP and keeps isolation while retained',
    () async {
      const entry = CatalogApplicationAdapter(
        namespace: 'local',
        sourceId: 'stream-client',
        title: 'Remote Game',
        source: CatalogSource(kind: CatalogSourceKind.local),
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

  test('a window event resolves startup without the 150 ms poll', () async {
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
  });

  test('dispose during a failing showLauncher() ends presentLauncher() '
      'without emitting on the closed error stream (A1)', () async {
    final sway = _GatedFailingCompositor();
    final controller = _controller(_FakeProcess(), sway, _FakeStore());
    final errors = <String>[];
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
    controller.onState.listen((_) => seen.add(controller.snapshot.guideState));

    await controller.openGuideMenu();
    await pumpEventQueue();

    expect(seen, contains(GuideSessionState.error));
    expect(controller.snapshot.guideState, GuideSessionState.error);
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
    final errors = <String>[];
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
}

class _ForegroundIsolation extends _FakeIsolation
    implements InputForegroundAware {
  final foreground = <bool>[];

  @override
  Future<void> setApplicationForeground(bool value) async =>
      foreground.add(value);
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
