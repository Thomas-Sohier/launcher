import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/domain/update_channel.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/desktop_mode_port.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_exit_confirm_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/models/settings_row_action.dart';
import 'package:switch_launcher/src/features/system/application/mount_watcher_port.dart';
import 'package:switch_launcher/src/features/system/application/system_info_port.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/features/update/application/app_update_port.dart';
import 'package:switch_launcher/src/features/update/application/update_check_store.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/features/update/models/release_notes_state.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/app_instance.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/desktop_mode_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

import 'support/lifecycle_fakes.dart';

const _game = CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: 'prey',
  source: CatalogSource(kind: CatalogSourceKind.manual),
  title: 'Prey',
  launchSpec: ApplicationLaunchSpec(executable: 'prey'),
);

const _other = CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: 'hades',
  source: CatalogSource(kind: CatalogSourceKind.manual),
  title: 'Hades',
  launchSpec: ApplicationLaunchSpec(executable: 'hades'),
);

const _availableUpdate = AvailableUpdate(
  version: '9.9.9',
  tagName: 'v9.9.9',
  notes: 'Release notes',
  downloadUrl: 'https://example.invalid/archive.tar.gz',
  sha256Url: 'https://example.invalid/archive.tar.gz.sha256',
);

class _FakeDesktopMode implements DesktopModePort {
  _FakeDesktopMode({this.log});

  final List<String>? log;
  int switchCalls = 0;

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> switchToDesktop() async {
    switchCalls++;
    log?.add('desktop');
  }
}

class _PausedController extends AppController {
  _PausedController({this.closeFails = false, this.log})
    : super(
        compositor: NoopCompositor(),
        process: NoProcessPort(),
        pausedStore: MemoryPausedSessionStore(),
        options: const LifecycleOptions(
          launchTimeout: Duration(milliseconds: 10),
          closeTimeout: Duration(milliseconds: 10),
        ),
      );

  final bool closeFails;
  final List<String>? log;
  int closeCalls = 0;
  bool _closed = false;

  @override
  AppInstance? get active => _closed ? null : pausedInstance(_game);

  @override
  bool get hasActive => !_closed;

  @override
  GuideSessionState get guideState => GuideSessionState.retained;

  @override
  bool get guideSessionActive => true;

  @override
  LifecycleState get state => LifecycleState.running;

  @override
  LifecycleSnapshot get snapshot => const FollowedSession(
    state: LifecycleState.paused,
    applicationId: 'local:prey',
    title: 'Prey',
    guideState: GuideSessionState.retained,
  );

  @override
  Future<bool> closeActive() async {
    closeCalls++;
    log?.add('close');
    if (!closeFails) _closed = true;
    return !closeFails;
  }
}

class _FakeUpdatePort implements AppUpdatePort {
  _FakeUpdatePort({this.latest, this.log});

  AvailableUpdate? latest;
  bool failCheck = false;
  final List<String>? log;
  int checkCalls = 0;
  int installCalls = 0;
  int restartCalls = 0;
  int healthyCalls = 0;

  @override
  bool get isSupported => true;

  @override
  String get unsupportedMessage => 'unsupported';

  @override
  Future<String?> rolledBackVersion() async => null;

  @override
  Future<AvailableUpdate?> checkLatest(
    String currentVersion, {
    UpdateChannel channel = UpdateChannel.stable,
  }) async {
    checkCalls++;
    if (failCheck) throw const AppUpdateException('Network unreachable');
    return latest;
  }

  @override
  Future<void> install(
    AvailableUpdate update, {
    void Function(UpdateInstallStage stage, double? progress)? onProgress,
  }) async {
    installCalls++;
    log?.add('install');
  }

  @override
  Future<void> restart() async {
    restartCalls++;
    log?.add('restart');
  }

  @override
  Future<void> confirmBootHealthy() async {
    healthyCalls++;
  }
}

class _StreamMountWatcher implements MountWatcherPort {
  _StreamMountWatcher(this._stream);

  final Stream<void> _stream;

  @override
  Stream<void> watchChanges() => _stream;
}

class _CountingSystemInfo implements SystemInfoPort {
  int reads = 0;

  @override
  Future<SystemInfo> read() async {
    reads++;
    return SystemInfo(machine: 'Read #$reads');
  }
}

void main() {
  group('SessionExitConfirm', () {
    test(
      'Desktop dock button asks confirmation when a game is paused, and closes it before switching',
      () async {
        final order = <String>[];
        final desktop = _FakeDesktopMode(log: order);
        final controller = _PausedController(log: order);
        final input = ManualInputService();
        await input.start([]);
        var tick = const Duration(seconds: 1);

        final container = ProviderContainer(
          overrides: [
            inputServiceProvider.overrideWithValue(input),
            appControllerProvider.overrideWithValue(controller),
            lifecycleSnapshotProvider.overrideWithValue(
              AsyncData(controller.snapshot),
            ),
            desktopModePortProvider.overrideWithValue(desktop),
            desktopModeAvailableProvider.overrideWith((_) async => true),
            dockProvider.overrideWithValue(const [
              DockAction.library,
              DockAction.controllers,
              DockAction.settings,
              DockAction.desktop,
              DockAction.power,
            ]),
            sectionsProvider.overrideWithValue([
              CatalogApplicationSection(
                name: 'All',
                entries: const [_game, _other],
              ),
            ]),
            compositorWarningProvider.overrideWithValue(null),
            monotonicClockProvider.overrideWithValue(() => tick),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(controller.dispose);
        addTearDown(input.dispose);

        final shell = container.read(shellControllerProvider.notifier);
        // Move to dock and select Desktop (index 3).
        expect(container.read(focusProvider.notifier).selectDock(3), isTrue);
        shell.navigate(NavKey.a);
        expect(desktop.switchCalls, 0);
        expect(
          container.read(modalProvider),
          const SessionExitConfirmState(
            runningTitle: 'Prey',
            reason: SessionExitReason.desktopMode,
          ),
        );

        // B cancels without closing or switching.
        shell.navigate(NavKey.b);
        expect(container.read(modalProvider), isNull);
        expect(controller.closeCalls, 0);
        expect(desktop.switchCalls, 0);

        // Open again, move to closeAndContinue, confirm with A.
        tick += const Duration(seconds: 1);
        shell.navigate(NavKey.a);
        shell.navigate(NavKey.down);
        shell.navigate(NavKey.a);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(container.read(modalProvider), isNull);
        expect(order, ['close', 'desktop']);
      },
    );

    test(
      'Desktop switch aborts with error toast when closing the paused game fails',
      () async {
        final desktop = _FakeDesktopMode();
        final controller = _PausedController(closeFails: true);
        final input = ManualInputService();
        await input.start([]);

        final container = ProviderContainer(
          overrides: [
            inputServiceProvider.overrideWithValue(input),
            appControllerProvider.overrideWithValue(controller),
            lifecycleSnapshotProvider.overrideWithValue(
              AsyncData(controller.snapshot),
            ),
            desktopModePortProvider.overrideWithValue(desktop),
            dockProvider.overrideWithValue(const [
              DockAction.desktop,
              DockAction.power,
            ]),
            sectionsProvider.overrideWithValue([
              CatalogApplicationSection(name: 'All', entries: const [_game]),
            ]),
            compositorWarningProvider.overrideWithValue(null),
            monotonicClockProvider.overrideWithValue(
              () => const Duration(seconds: 1),
            ),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(controller.dispose);
        addTearDown(input.dispose);

        final shell = container.read(shellControllerProvider.notifier);
        container.read(focusProvider.notifier).selectDock(0);
        shell.navigate(NavKey.a);
        shell.navigate(NavKey.down);
        shell.navigate(NavKey.a);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(controller.closeCalls, 1);
        expect(desktop.switchCalls, 0);
        expect(container.read(toastProvider)?.severity, ToastSeverity.error);
      },
    );

    test(
      'Software update install asks confirmation when a game is paused, then closes and installs',
      () async {
        var tick = const Duration(seconds: 1);
        final order = <String>[];
        final updatePort = _FakeUpdatePort(
          latest: _availableUpdate,
          log: order,
        );
        final controller = _PausedController(log: order);
        final input = ManualInputService();
        await input.start([]);

        final container = ProviderContainer(
          overrides: [
            inputServiceProvider.overrideWithValue(input),
            appControllerProvider.overrideWithValue(controller),
            lifecycleSnapshotProvider.overrideWithValue(
              AsyncData(controller.snapshot),
            ),
            monotonicClockProvider.overrideWithValue(() => tick),
            appUpdatePortProvider.overrideWithValue(updatePort),
            updateCheckStoreProvider.overrideWithValue(
              MemoryUpdateCheckStore(),
            ),
            compositorWarningProvider.overrideWithValue(null),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(controller.dispose);
        addTearDown(input.dispose);

        final shell = container.read(shellControllerProvider.notifier);
        await container.read(appUpdateProvider.notifier).checkForUpdate();
        expect(container.read(appUpdateProvider), isA<AppUpdateAvailable>());

        await container
            .read(settingsActionsProvider)
            .execute(SettingsRowAction.checkOrInstallUpdate);
        // The release notes come first; A installs.
        final notes = container.read(modalProvider);
        expect(notes, isA<ReleaseNotesState>());
        shell.navigate(NavKey.a);
        expect(updatePort.installCalls, 0);
        final prompt = SessionExitConfirmState(
          runningTitle: 'Prey',
          reason: SessionExitReason.updateRestart,
          back: notes,
        );
        expect(container.read(modalProvider), prompt);

        // B, or A on Cancel, goes back to the notes it was opened from.
        for (final key in [NavKey.b, NavKey.a]) {
          shell.navigate(key);
          expect(container.read(modalProvider), notes);
          tick += const Duration(seconds: 1);
          shell.navigate(NavKey.a);
          expect(container.read(modalProvider), prompt);
        }

        shell.navigate(NavKey.down);
        shell.navigate(NavKey.a);
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(order, ['close', 'install', 'restart']);
      },
    );
  });

  group('Quick search from Home', () {
    test(
      'NavKey.minus on Home opens library search and returns to Home on empty cancel',
      () async {
        final input = ManualInputService();
        await input.start([]);

        final container = ProviderContainer(
          overrides: [
            inputServiceProvider.overrideWithValue(input),
            appControllerProvider.overrideWithValue(null),
            sectionsProvider.overrideWithValue([
              CatalogApplicationSection(
                name: 'All',
                entries: const [_game, _other],
              ),
            ]),
            allSoftwareProvider.overrideWithValue(
              AllSoftwareFolder(
                title: 'All software',
                children: const [_game, _other],
              ),
            ),
            compositorWarningProvider.overrideWithValue(null),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(input.dispose);

        final shell = container.read(shellControllerProvider.notifier);
        expect(container.read(focusProvider).isFolderOpen, isFalse);

        shell.navigate(NavKey.minus);
        expect(
          container.read(focusProvider).currentFolder,
          isA<AllSoftwareFolder>(),
        );
        expect(container.read(textEntryProvider), isNotNull);

        // Cancelling without typing returns right back to the home screen.
        container.read(textEntryProvider.notifier).cancel();
        await Future<void>.delayed(Duration.zero);
        expect(container.read(focusProvider).isFolderOpen, isFalse);
      },
    );
  });

  group('Passive update check & boot health monitor', () {
    test(
      'checkIfDue throttles to 24 h, stays silent offline, and exposes badge',
      () async {
        var now = DateTime.utc(2026, 12, 25, 10);
        final store = MemoryUpdateCheckStore();
        final port = _FakeUpdatePort(latest: _availableUpdate);

        final container = ProviderContainer(
          overrides: [
            appUpdatePortProvider.overrideWithValue(port),
            updateCheckStoreProvider.overrideWithValue(store),
            clockProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(container.dispose);

        await container.read(appUpdateProvider.notifier).checkIfDue();
        expect(port.checkCalls, 1);
        expect(container.read(hasUpdateAvailableProvider), isTrue);
        expect(container.read(toastProvider), isNull);

        // Within 24 h: does not hit the network again.
        now = now.add(const Duration(hours: 6));
        await container.read(appUpdateProvider.notifier).checkIfDue();
        expect(port.checkCalls, 1);

        // After 24 h, offline error: silent (no error toast).
        now = now.add(const Duration(hours: 20));
        port.failCheck = true;
        await container.read(appUpdateProvider.notifier).checkIfDue();
        expect(port.checkCalls, 2);
        expect(container.read(toastProvider), isNull);
      },
    );

    test('bootHealthMonitorProvider confirms boot health after 15 seconds', () {
      fakeAsync((async) {
        final port = _FakeUpdatePort();
        final container = ProviderContainer(
          overrides: [
            appUpdatePortProvider.overrideWithValue(port),
            firstFrameRasterizedProvider.overrideWithValue(Future<void>.value),
          ],
        );
        addTearDown(container.dispose);

        container.read(bootHealthMonitorProvider);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 14));
        expect(port.healthyCalls, 0);

        async.elapse(const Duration(seconds: 1));
        expect(port.healthyCalls, 1);
      });
    });
  });

  test('a screen that never renders is never confirmed', () {
    fakeAsync((async) {
      final port = _FakeUpdatePort();
      final frame = Completer<void>();
      final container = ProviderContainer(
        overrides: [
          appUpdatePortProvider.overrideWithValue(port),
          firstFrameRasterizedProvider.overrideWithValue(() => frame.future),
        ],
      );
      addTearDown(container.dispose);

      container.read(bootHealthMonitorProvider);
      async.elapse(const Duration(minutes: 5));
      expect(port.healthyCalls, 0);

      // The delay starts with the frame.
      frame.complete();
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 14));
      expect(port.healthyCalls, 0);
      async.elapse(const Duration(seconds: 1));
      expect(port.healthyCalls, 1);
    });
  });

  group('Mount rescan & localized compositor warnings', () {
    test(
      'mountRescanProvider invalidates systemInfoProvider on mount change',
      () async {
        final controller = StreamController<void>.broadcast();
        final watcher = _StreamMountWatcher(controller.stream);
        final info = _CountingSystemInfo();
        final container = ProviderContainer(
          overrides: [
            mountWatcherPortProvider.overrideWithValue(watcher),
            systemInfoPortProvider.overrideWithValue(info),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(controller.close);

        container.read(mountRescanProvider);
        final first = await container.read(systemInfoProvider.future);
        expect(first.machine, 'Read #1');

        controller.add(null);
        await Future<void>.delayed(Duration.zero);

        final second = await container.read(systemInfoProvider.future);
        expect(second.machine, 'Read #2');
      },
    );

    test(
      'ShellController shows translated toast for secondary Xwayland warning',
      () async {
        final input = ManualInputService();
        await input.start([]);

        final container = ProviderContainer(
          overrides: [
            inputServiceProvider.overrideWithValue(input),
            appControllerProvider.overrideWithValue(null),
            compositorWarningProvider.overrideWithValue(null),
            compositorBootWarningsProvider.overrideWithValue(const [
              CompositorWarning.secondaryXwaylandUnavailable,
            ]),
            settingsProvider.overrideWithValue(const Settings(language: 'fr')),
          ],
        );
        addTearDown(container.dispose);
        addTearDown(input.dispose);

        container.read(shellControllerProvider);
        await Future<void>.delayed(Duration.zero);

        expect(
          container.read(toastProvider)?.message,
          'Second Xwayland indisponible ; certains jeux Steam peuvent ne pas s’afficher',
        );
      },
    );
  });
}
