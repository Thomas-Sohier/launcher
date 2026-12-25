import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_error.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

import 'support/lifecycle_fakes.dart';

/// Pure fake implementation of [LifecycleControllerPort] with no dependency on
/// `AppController`, proving that providers and [ShellController] only need the
/// contract.
class FakeLifecycleController implements LifecycleControllerPort {
  final _states = StreamController<LifecycleState>.broadcast(sync: true);
  final _signals = StreamController<ControllerSignal>.broadcast(sync: true);
  final _errors = StreamController<LifecycleError>.broadcast(sync: true);

  final calls = <String>[];

  AppInstance? _active;
  GuideSessionState _guideState = GuideSessionState.closed;
  bool _guideIsOpen = false;
  bool _guideSessionActive = false;
  bool _quickMenuOpen = false;
  bool _inputIsolationHeld = false;
  bool _hasPendingLaunch = false;
  LifecycleState _state = LifecycleState.stopped;
  LifecycleSnapshot _snapshot = const NoSession();

  void emit({
    AppInstance? active,
    bool clearActive = false,
    GuideSessionState? guideState,
    bool? guideIsOpen,
    bool? guideSessionActive,
    bool? quickMenuOpen,
    bool? inputIsolationHeld,
    bool? hasPendingLaunch,
    LifecycleState? state,
    bool? applicationInFront,
    bool? launching,
    String? applicationId,
    String? title,
    ControllerSignal? signal,
  }) {
    if (clearActive) {
      _active = null;
    } else if (active != null) {
      _active = active;
    }
    if (guideState != null) _guideState = guideState;
    if (guideIsOpen != null) _guideIsOpen = guideIsOpen;
    if (guideSessionActive != null) _guideSessionActive = guideSessionActive;
    if (quickMenuOpen != null) _quickMenuOpen = quickMenuOpen;
    if (inputIsolationHeld != null) _inputIsolationHeld = inputIsolationHeld;
    if (hasPendingLaunch != null) _hasPendingLaunch = hasPendingLaunch;
    if (state != null) _state = state;

    final current = _active;
    _snapshot = current != null
        ? FollowedSession(
            state: _state,
            applicationId: applicationId ?? current.id,
            title: title ?? current.entry.title,
            guideState: _guideState,
            applicationInFront: applicationInFront ?? false,
            launching: launching ?? false,
          )
        : (launching ?? false)
        ? PendingLaunch(applicationId: applicationId!, title: title!)
        : const NoSession();
    _states.add(_state);
    if (signal != null) _signals.add(signal);
  }

  void emitError(LifecycleError error) => _errors.add(error);

  @override
  AppInstance? get active => _active;

  @override
  GuideSessionState get guideState => _guideState;

  @override
  bool get guideIsOpen => _guideIsOpen;

  @override
  bool get guideSessionActive => _guideSessionActive;

  @override
  bool get quickMenuOpen => _quickMenuOpen;

  @override
  bool get inputIsolationHeld => _inputIsolationHeld;

  @override
  bool get hasActive => _active != null;

  @override
  bool get hasPendingLaunch => _hasPendingLaunch;

  @override
  LifecycleState get state => _state;

  @override
  LifecycleSnapshot get snapshot => _snapshot;

  @override
  Stream<LifecycleState> get onState => _states.stream;

  @override
  Stream<ControllerSignal> get onSignal => _signals.stream;

  @override
  Stream<LifecycleError> get onError => _errors.stream;

  @override
  void updateOptions(LifecycleOptions next) => calls.add('updateOptions');

  @override
  Future<void> launch(CatalogApplication entry) async {
    calls.add('launch:${entry.id}');
    emit(
      active: pausedInstance(entry),
      state: LifecycleState.running,
      guideState: GuideSessionState.closed,
      applicationInFront: true,
    );
  }

  @override
  void cancelPendingLaunch() {
    calls.add('cancelPendingLaunch');
    emit(
      clearActive: true,
      hasPendingLaunch: false,
      state: LifecycleState.stopped,
      applicationId: '',
      title: '',
      signal: ControllerSignal.home,
    );
  }

  @override
  Future<void> handleGuide() async {
    calls.add('handleGuide');
    emit(
      guideState: GuideSessionState.open,
      guideIsOpen: true,
      guideSessionActive: true,
      state: LifecycleState.paused,
      applicationInFront: true,
      signal: ControllerSignal.guideMenu,
    );
  }

  @override
  Future<void> openGuideMenu() async {
    calls.add('openGuideMenu');
    emit(
      guideState: GuideSessionState.open,
      guideIsOpen: true,
      guideSessionActive: true,
      signal: ControllerSignal.guideMenu,
    );
  }

  @override
  Future<void> retainSessionAtLauncher() async {
    calls.add('retainSessionAtLauncher');
    emit(
      guideState: GuideSessionState.retained,
      guideIsOpen: false,
      guideSessionActive: false,
      applicationInFront: false,
      signal: ControllerSignal.home,
    );
  }

  @override
  Future<bool> openQuickMenu() async {
    calls.add('openQuickMenu');
    emit(quickMenuOpen: true);
    return true;
  }

  @override
  Future<void> closeQuickMenu() async {
    calls.add('closeQuickMenu');
    emit(quickMenuOpen: false);
  }

  @override
  Future<void> pause() async {
    calls.add('pause');
    emit(state: LifecycleState.paused, signal: ControllerSignal.pausedOverlay);
  }

  @override
  Future<void> resume() => returnToSession();

  @override
  Future<void> returnToSession() async {
    calls.add('returnToSession');
    emit(
      state: LifecycleState.running,
      guideState: GuideSessionState.closed,
      guideIsOpen: false,
      guideSessionActive: false,
      applicationInFront: true,
      signal: ControllerSignal.home,
    );
  }

  @override
  Future<bool> closeActive() async {
    calls.add('closeActive');
    emit(
      clearActive: true,
      state: LifecycleState.stopped,
      guideState: GuideSessionState.closed,
      guideIsOpen: false,
      guideSessionActive: false,
      applicationInFront: false,
      applicationId: '',
      title: '',
      signal: ControllerSignal.home,
    );
    return true;
  }

  @override
  Future<void> wakeDisplay() async => calls.add('wakeDisplay');

  @override
  Future<void> presentLauncher({
    Duration timeout = const Duration(seconds: 15),
    Duration retryEvery = const Duration(milliseconds: 250),
  }) async => calls.add('presentLauncher');

  @override
  Future<void> recoverOrphans() async => calls.add('recoverOrphans');

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    await _states.close();
    await _signals.close();
    await _errors.close();
  }
}

class _FakeConfig extends ConfigNotifier {
  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: const Settings(language: 'en'),
    sections: const [
      MenuSection(name: 'Games', entries: [_game]),
    ],
  );
}

const _game = MenuEntry(id: 'demo:hades', title: 'Hades', exec: 'hades');

void main() {
  final game = _game.toCatalogApplication();

  test(
    'reactive lifecycle providers work with a fake LifecycleControllerPort',
    () async {
      final fake = FakeLifecycleController();
      final container = ProviderContainer(
        overrides: [appControllerProvider.overrideWithValue(fake)],
      );
      addTearDown(container.dispose);
      addTearDown(fake.dispose);

      // Keep StreamProvider and derived providers subscribed.
      final snapshots = <LifecycleSnapshot?>[];
      container.listen(
        lifecycleSnapshotProvider,
        (_, next) => snapshots.add(next.value),
        fireImmediately: true,
      );
      await pumpEventQueue();

      expect(container.read(applicationOnScreenProvider), isFalse);
      expect(container.read(applicationInFrontProvider), isFalse);
      expect(container.read(retainedSessionProvider), isNull);

      await fake.launch(game);
      await pumpEventQueue();

      expect(container.read(applicationOnScreenProvider), isTrue);
      expect(container.read(applicationInFrontProvider), isTrue);
      expect(container.read(retainedSessionProvider), isNull);
      expect(snapshots.last?.applicationId, game.id);

      await fake.handleGuide();
      await pumpEventQueue();

      expect(container.read(applicationOnScreenProvider), isFalse);
      expect(container.read(applicationInFrontProvider), isTrue);
      expect(container.read(retainedSessionProvider), isNull);

      await fake.retainSessionAtLauncher();
      await pumpEventQueue();

      expect(container.read(applicationOnScreenProvider), isFalse);
      expect(container.read(applicationInFrontProvider), isFalse);
      expect(container.read(retainedSessionProvider)?.id, game.id);

      await fake.returnToSession();
      await pumpEventQueue();

      expect(container.read(applicationOnScreenProvider), isTrue);
      expect(container.read(applicationInFrontProvider), isTrue);
      expect(container.read(retainedSessionProvider), isNull);

      await fake.closeActive();
      await pumpEventQueue();

      expect(container.read(applicationOnScreenProvider), isFalse);
      expect(container.read(applicationInFrontProvider), isFalse);
      expect(container.read(retainedSessionProvider), isNull);
      expect(snapshots.last, const NoSession());
    },
  );

  test(
    'ShellController runs on a fake LifecycleControllerPort without AppController',
    () async {
      final fake = FakeLifecycleController();
      final input = ManualInputService();
      await input.start([]);
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(fake),
          compositorWarningProvider.overrideWithValue(null),
          configProvider.overrideWith(_FakeConfig.new),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(input.dispose);
      addTearDown(fake.dispose);
      await container.read(configProvider.future);

      final toasts = <Toast>[];
      container.listen(toastProvider, (_, next) {
        if (next != null) toasts.add(next);
      });

      final shell = container.read(shellControllerProvider.notifier);

      // Pending launch cancelled with B.
      fake.emit(
        hasPendingLaunch: true,
        launching: true,
        state: LifecycleState.stopped,
        applicationId: game.id,
        title: game.title,
      );
      shell.navigate(NavKey.b);
      expect(fake.calls, contains('cancelPendingLaunch'));

      // Starting session closed with B.
      fake.emit(
        active: pausedInstance(game),
        state: LifecycleState.starting,
        applicationInFront: false,
      );
      shell.navigate(NavKey.b);
      await pumpEventQueue();
      expect(fake.calls, contains('closeActive'));

      // Running -> Guide opens overlay -> Retain hides overlay -> Return -> Close.
      await fake.launch(game);
      await fake.handleGuide();
      await pumpEventQueue();
      expect(container.read(overlayProvider), OverlayChoice.resume);

      await fake.retainSessionAtLauncher();
      await pumpEventQueue();
      expect(container.read(overlayProvider), isNull);

      await fake.returnToSession();
      await fake.closeActive();
      await pumpEventQueue();
      expect(container.read(overlayProvider), isNull);

      // Errors from the port become translated error toasts.
      fake.emitError(
        const LifecycleError(LifecycleErrorKind.launchFailed, title: 'Hades'),
      );
      await pumpEventQueue();
      expect(toasts, isNotEmpty);
      expect(toasts.last.isError, isTrue);
    },
  );
}
