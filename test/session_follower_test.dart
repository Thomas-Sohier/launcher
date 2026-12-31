import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:switch_launcher/src/app/shell/input/quick_menu_input.dart';
import 'package:switch_launcher/src/app/shell/session_follower.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_profile.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_session.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/game_resolution/game_resolution_port.dart';
import 'package:switch_launcher/src/features/game_resolution/game_resolution_session.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_applier.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/game_resolution_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';

import 'support/lifecycle_fakes.dart';

class _Applier implements PerfProfileApplier {
  final calls = <String>[];

  @override
  void Function() addMutatedListener(void Function() listener) => () {};

  @override
  Future<List<PerfField>> apply(String appId) async {
    calls.add('apply:$appId');
    return const [];
  }

  @override
  Future<List<PerfField>> restore() async {
    calls.add('restore');
    return const [];
  }

  @override
  Future<List<PerfField>> enterHome({bool gameEnded = false}) async {
    calls.add('enterHome');
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _History extends LaunchHistoryNotifier {
  @override
  Future<List<LaunchRecord>> build() async => const [];

  @override
  Future<void> observe(LifecycleSnapshot snapshot) async {}
}

class _Controller extends AppController {
  _Controller()
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  final _states = StreamController<LifecycleState>.broadcast(sync: true);
  LifecycleState _state = LifecycleState.stopped;
  GuideSessionState _guideState = GuideSessionState.closed;
  bool _quickMenuOpen = false;

  void to(
    LifecycleState next, {
    GuideSessionState? guideState,
    bool? quickMenuOpen,
  }) {
    _state = next;
    if (guideState != null) _guideState = guideState;
    if (quickMenuOpen != null) _quickMenuOpen = quickMenuOpen;
    _states.add(next);
  }

  @override
  Stream<LifecycleState> get onState => _states.stream;
  @override
  GuideSessionState get guideState => _guideState;
  @override
  bool get quickMenuOpen => _quickMenuOpen;
  @override
  LifecycleSnapshot get snapshot => FollowedSession(
    state: _state,
    guideState: _guideState,
    applicationId: 'steam:1',
    title: 'Hades',
  );
}

class _CountingControllerPort implements ControllerProfilePort {
  int paddleCalls = 0;
  int gyroCalls = 0;

  @override
  bool get isSupported => true;

  @override
  GyroFallbackCapabilities get gyroCapabilities =>
      const GyroFallbackCapabilities();

  @override
  Future<void> setTargetGamepad(GamepadTarget target) async {}

  @override
  Future<void> setPaddleMappings(Map<String, String> mappings) async {
    paddleCalls++;
  }

  @override
  Future<void> setGyroConfig(GyroConfig config) async {
    gyroCalls++;
  }

  @override
  Future<void> setKeyboardNav(bool enabled) async {}
}

class _CountingEnhancementSession extends EnhancementSession {
  _CountingEnhancementSession()
    : super(
        ports: const [],
        values: (_) async => const EnhancementValues(),
        onFailed: (_, _) {},
      );

  int clearCalls = 0;

  @override
  void clear() {
    clearCalls++;
    super.clear();
  }
}

class _ResolutionPort implements GameResolutionPort {
  final sizes = <PixelSize?>[];

  @override
  bool get isSupported => true;

  @override
  Future<void> setSize(PixelSize? size) async => sizes.add(size);

  @override
  Future<void> dispose() async {}
}

void main() {
  test('the render resolution lasts as long as the session', () async {
    final ctrl = _Controller();
    final port = _ResolutionPort();
    final resolution = GameResolutionSession(
      port,
      screen: () => (width: 2560, height: 1600),
    );
    final follower = Provider(
      (ref) => SessionFollower(ref, QuickMenuInput(ref)),
    );
    final c = ProviderContainer(
      overrides: [
        appControllerProvider.overrideWithValue(ctrl),
        perfProfileApplierProvider.overrideWithValue(_Applier()),
        gameResolutionSessionProvider.overrideWithValue(resolution),
        launchHistoryProvider.overrideWith(_History.new),
      ],
    );
    addTearDown(c.dispose);
    addTearDown(ctrl.dispose);
    final subs = c.read(follower).follow(ctrl);
    addTearDown(() {
      for (final s in subs) {
        s.cancel();
      }
    });

    await resolution.begin(50);
    ctrl.to(LifecycleState.starting);
    ctrl.to(LifecycleState.running);
    ctrl.to(LifecycleState.paused, guideState: GuideSessionState.open);
    await pumpEventQueue();
    // The second one answers the Steam client, which writes its own size.
    const half = (width: 1280, height: 800);
    expect(port.sizes, [half, half]);

    ctrl.to(LifecycleState.stopped, guideState: GuideSessionState.closed);
    await pumpEventQueue();
    expect(port.sizes, [half, half, null]);
  });

  test('follow registers a single onState listener and clears enhancements '
      'only on terminal states', () {
    final ctrl = _Controller();
    final applier = _Applier();
    final enhancements = _CountingEnhancementSession();
    final follower = Provider(
      (ref) => SessionFollower(ref, QuickMenuInput(ref)),
    );
    final c = ProviderContainer(
      overrides: [
        appControllerProvider.overrideWithValue(ctrl),
        perfProfileApplierProvider.overrideWithValue(applier),
        enhancementSessionProvider.overrideWithValue(enhancements),
        launchHistoryProvider.overrideWith(_History.new),
      ],
    );
    addTearDown(c.dispose);
    addTearDown(ctrl.dispose);
    final subs = c.read(follower).follow(ctrl);
    addTearDown(() {
      for (final s in subs) {
        s.cancel();
      }
    });

    expect(subs, hasLength(1));

    ctrl.to(LifecycleState.starting);
    ctrl.to(LifecycleState.running);
    ctrl.to(LifecycleState.paused, guideState: GuideSessionState.open);
    expect(enhancements.clearCalls, 0);

    ctrl.to(LifecycleState.stopped, guideState: GuideSessionState.closed);
    expect(enhancements.clearCalls, 1);

    ctrl.to(LifecycleState.failed, guideState: GuideSessionState.closed);
    expect(enhancements.clearCalls, 2);
  });

  test('profile applied on running, restored once terminal, left alone '
      'while the session is retained', () {
    final ctrl = _Controller();
    final applier = _Applier();
    final follower = Provider(
      (ref) => SessionFollower(ref, QuickMenuInput(ref)),
    );
    final c = ProviderContainer(
      overrides: [
        appControllerProvider.overrideWithValue(ctrl),
        perfProfileApplierProvider.overrideWithValue(applier),
        launchHistoryProvider.overrideWith(_History.new),
      ],
    );
    addTearDown(c.dispose);
    addTearDown(ctrl.dispose);
    final subs = c.read(follower).follow(ctrl);
    addTearDown(() {
      for (final s in subs) {
        s.cancel();
      }
    });

    ctrl.to(LifecycleState.running);
    expect(applier.calls, ['apply:steam:1']);

    ctrl.to(LifecycleState.running, guideState: GuideSessionState.retained);
    ctrl.to(LifecycleState.resuming, guideState: GuideSessionState.retained);
    expect(applier.calls, ['apply:steam:1']);

    ctrl.to(LifecycleState.stopped, guideState: GuideSessionState.closed);
    expect(applier.calls, ['apply:steam:1', 'enterHome']);
  });

  test(
    'overlay transitions do not reload the InputPlumber controller profile',
    () async {
      final ctrl = _Controller();
      final applier = _Applier();
      final port = _CountingControllerPort();
      final follower = Provider(
        (ref) => SessionFollower(ref, QuickMenuInput(ref)),
      );
      final c = ProviderContainer(
        overrides: [
          appControllerProvider.overrideWithValue(ctrl),
          perfProfileApplierProvider.overrideWithValue(applier),
          controllerProfilePortProvider.overrideWithValue(port),
          launchHistoryProvider.overrideWith(_History.new),
        ],
      );
      addTearDown(c.dispose);
      addTearDown(ctrl.dispose);
      final subs = c.read(follower).follow(ctrl);
      addTearDown(() {
        for (final s in subs) {
          s.cancel();
        }
      });

      ctrl.to(LifecycleState.running);
      await pumpEventQueue();
      expect(port.paddleCalls, 1);
      expect(port.gyroCalls, 1);

      // Opening Guide or Quick Menu emits `running` with overlay state:
      // must not re-push YAML profiles to InputPlumber.
      ctrl.to(LifecycleState.running, guideState: GuideSessionState.acquiring);
      ctrl.to(LifecycleState.running, guideState: GuideSessionState.open);
      ctrl.to(
        LifecycleState.running,
        guideState: GuideSessionState.closed,
        quickMenuOpen: true,
      );
      ctrl.to(
        LifecycleState.running,
        guideState: GuideSessionState.closed,
        quickMenuOpen: false,
      );
      await pumpEventQueue();
      expect(port.paddleCalls, 1);
      expect(port.gyroCalls, 1);
    },
  );
}
