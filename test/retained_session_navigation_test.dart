import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/session_switch/application/session_switch_provider.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

const _kodi = CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: 'kodi',
  source: CatalogSource(kind: CatalogSourceKind.local),
  title: 'Kodi',
  launchSpec: ApplicationLaunchSpec(executable: 'kodi'),
);
const _firefox = CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: 'firefox',
  source: CatalogSource(kind: CatalogSourceKind.local),
  title: 'Firefox',
  launchSpec: ApplicationLaunchSpec(executable: 'firefox'),
);

void main() {
  /// Shell over a fixed row (Firefox, Kodi) with [controller] retaining Kodi.
  Future<ProviderContainer> setUpShell(_RetainedController controller) async {
    final input = ManualInputService();
    await input.start([]);
    final container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(controller),
        lifecycleSnapshotProvider.overrideWithValue(
          AsyncData(controller.snapshot),
        ),
        sectionsProvider.overrideWithValue([
          CatalogApplicationSection(
            name: 'Apps',
            entries: const [_firefox, _kodi],
          ),
        ]),
        compositorWarningProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(controller.dispose);
    addTearDown(input.dispose);
    return container;
  }

  test('the retained session leads the row under the cursor', () async {
    final container = await setUpShell(_RetainedController(session: _kodi));

    final focus = container.read(focusProvider);
    expect(focus.currentEntries.map((node) => node.id), [
      'local:kodi',
      'local:firefox',
    ]);
    expect(focus.selectedNode?.id, 'local:kodi');
  });

  test('B gives up an application still starting', () async {
    final controller = _StartingController();
    final container = await setUpShell(controller);

    container.read(shellControllerProvider.notifier).navigate(NavKey.b);

    expect(controller.closeCalls, 1);
  });

  test('A on the retained session tile resumes it', () async {
    final controller = _RetainedController(session: _kodi);
    final container = await setUpShell(controller);

    container.read(shellControllerProvider.notifier).navigate(NavKey.a);

    expect(controller.resumeCalls, 1);
    expect(container.read(sessionSwitchProvider), isNull);
    expect(controller.launched, isEmpty);
  });

  test('A on another application asks, Cancel being the default', () async {
    final controller = _RetainedController(session: _kodi);
    final container = await setUpShell(controller);
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.right); // Firefox
    shell.navigate(NavKey.a);

    final prompt = container.read(sessionSwitchProvider);
    expect(prompt?.running.id, 'local:kodi');
    expect(prompt?.target.id, 'local:firefox');
    expect(prompt?.selected, SessionSwitchChoice.cancel);

    // A double press lands on Cancel: the session survives.
    shell.navigate(NavKey.a);
    await pumpEventQueue();
    expect(container.read(sessionSwitchProvider), isNull);
    expect(controller.closeCalls, 0);
    expect(controller.resumeCalls, 0);
    expect(controller.launched, isEmpty);
  });

  test('B dismisses the prompt without closing anything', () async {
    final controller = _RetainedController(session: _kodi);
    final container = await setUpShell(controller);
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.right);
    shell.navigate(NavKey.a);
    shell.navigate(NavKey.b);

    expect(container.read(sessionSwitchProvider), isNull);
    expect(controller.closeCalls, 0);
    expect(controller.launched, isEmpty);
  });

  test('confirming closes the session, then starts the target', () async {
    final controller = _RetainedController(session: _kodi);
    final container = await setUpShell(controller);
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.right);
    shell.navigate(NavKey.a);
    shell.navigate(NavKey.down); // Close and start
    expect(
      container.read(sessionSwitchProvider)?.selected,
      SessionSwitchChoice.close,
    );
    shell.navigate(NavKey.a);
    await pumpEventQueue();

    expect(container.read(sessionSwitchProvider), isNull);
    expect(controller.closeCalls, 1);
    expect(controller.launched.map((entry) => entry.id), ['local:firefox']);
  });

  test('a close that fails keeps the session and starts nothing', () async {
    final controller = _RetainedController(session: _kodi, closeFails: true);
    final container = await setUpShell(controller);
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.right);
    shell.navigate(NavKey.a);
    shell.navigate(NavKey.down);
    shell.navigate(NavKey.a);
    await pumpEventQueue();

    expect(controller.closeCalls, 1);
    expect(controller.launched, isEmpty);
    expect(
      container.read(toastProvider),
      const Toast(
        'The running software could not be closed.',
        severity: ToastSeverity.error,
      ),
    );
  });

  test('the dock stays reachable while a session is retained', () async {
    final controller = _RetainedController(session: _kodi);
    final container = await setUpShell(controller);
    final shell = container.read(shellControllerProvider.notifier);

    shell.navigate(NavKey.down);
    expect(container.read(focusProvider).region, FocusRegion.dock);
    shell.navigate(NavKey.right);
    shell.navigate(NavKey.right);
    shell.navigate(NavKey.right); // Power
    shell.navigate(NavKey.a);
    expect(container.read(powerMenuProvider), PowerAction.sleep);
    expect(controller.resumeCalls, 0);
  });

  test(
    'the Guide menu reaches the Power menu while a session is retained',
    () async {
      final input = ManualInputService();
      await input.start([]);
      final controller = _RetainedController();
      final container = ProviderContainer(
        overrides: [
          inputServiceProvider.overrideWithValue(input),
          appControllerProvider.overrideWithValue(controller),
          compositorWarningProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);
      addTearDown(controller.dispose);
      addTearDown(input.dispose);
      final shell = container.read(shellControllerProvider.notifier);

      // The retained session shows the Guide surface.
      container.read(overlayProvider.notifier).show();
      // Power is the last row: one Up wraps from Resume onto it.
      shell.navigate(NavKey.up);
      expect(container.read(overlayProvider), OverlayChoice.power);

      shell.navigate(NavKey.a);
      expect(container.read(powerMenuProvider), PowerAction.sleep);
      expect(controller.resumeCalls, 0);

      // B closes the modal and lands back on the same row, session untouched.
      shell.navigate(NavKey.b);
      expect(container.read(powerMenuProvider), isNull);
      expect(container.read(overlayProvider), OverlayChoice.power);
      expect(controller.resumeCalls, 0);
    },
  );

  test('Settings returns to its entry context', () async {
    final input = ManualInputService();
    await input.start([]);
    final controller = _RetainedController();
    final container = ProviderContainer(
      overrides: [
        inputServiceProvider.overrideWithValue(input),
        appControllerProvider.overrideWithValue(controller),
        compositorWarningProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(controller.dispose);
    addTearDown(input.dispose);
    final shell = container.read(shellControllerProvider.notifier);

    shell.openSettings(fromGuide: true);
    shell.leaveSettings();
    expect(container.read(overlayProvider), OverlayChoice.resume);

    container.read(overlayProvider.notifier).hide();
    shell.openSettings();
    shell.leaveSettings();
    expect(container.read(overlayProvider), isNull);
  });
}

class _RetainedController extends AppController {
  _RetainedController({this.session, this.closeFails = false})
    : super(
        compositor: _NoopSway(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  /// The application kept at the launcher; null for the snapshot-only fake.
  final CatalogApplication? session;

  /// Simulates a teardown that did not go through.
  final bool closeFails;

  int resumeCalls = 0;
  int closeCalls = 0;
  final launched = <CatalogApplication>[];
  var _closed = false;

  @override
  AppInstance? get active {
    final session = this.session;
    if (session == null || _closed) return null;
    return AppInstance(
      entry: session,
      process: _NoProcess(),
      pid: 4242,
      pgid: 4242,
      state: LifecycleState.paused,
    );
  }

  @override
  bool get hasActive => active != null;

  @override
  GuideSessionState get guideState => GuideSessionState.retained;

  @override
  bool get guideSessionActive => true;

  @override
  LifecycleState get state => LifecycleState.running;

  @override
  LifecycleSnapshot get snapshot => LifecycleSnapshot(
    state: LifecycleState.paused,
    applicationId: session?.id ?? '',
    title: session?.title ?? '',
    guideState: GuideSessionState.retained,
  );

  @override
  Future<void> returnToSession() async => resumeCalls++;

  @override
  Future<void> closeActive() async {
    closeCalls++;
    if (!closeFails) _closed = true;
  }

  @override
  Future<void> launch(CatalogApplication entry) async => launched.add(entry);
}

/// An application whose window has not appeared yet.
class _StartingController extends _RetainedController {
  _StartingController() : super(session: _kodi);

  @override
  LifecycleState get state => LifecycleState.starting;

  @override
  GuideSessionState get guideState => GuideSessionState.closed;
}

class _NoProcess implements ProcessHandle {
  @override
  int get pid => 4242;

  @override
  Future<int> get exitCode => Completer<int>().future;
}

class _NoopSway implements CompositorPort {
  @override
  Stream<CompositorWindowEvent> get onWindow => const Stream.empty();

  @override
  Future<CompositorWindow?> findWindow(Set<int> pids) async => null;

  @override
  Future<void> presentApplication(
    int windowId, {
    required bool fullscreen,
  }) async {}

  @override
  Future<void> adoptApplicationWindow(int windowId) async {}

  @override
  Future<void> showApplication(int? windowId) async {}

  @override
  Future<void> showLauncher() async {}

  @override
  Future<void> wakeDisplay() async {}

  @override
  Future<void> close() async {}
}
