// Touch screen: a first tap selects, a tap on the selection is A, drawn
// buttons are their key, a swipe walks the D-pad.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_port.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_container.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_reader_port.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_viewer_provider.dart';
import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/dock_action.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/application/power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/remove_confirm_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_schema.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/connectivity_providers.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

import 'support/lifecycle_fakes.dart';

class _RecordingPower implements PowerPort {
  final executed = <PowerAction>[];

  @override
  Future<void> execute(PowerAction action) async => executed.add(action);
}

class _FakeConnectivity implements ConnectivityPort {
  ConnectivityStatus status = const ConnectivityStatus(
    wifi: true,
    bluetooth: false,
  );
  final calls = <String>[];

  @override
  Future<ConnectivityStatus> read() async => status;

  @override
  Stream<ConnectivityStatus> watch() => const Stream.empty();

  @override
  Future<void> setWifi({required bool on}) async {
    calls.add('wifi:$on');
    status = status.copyWith(wifi: on);
  }

  @override
  Future<void> setBluetooth({required bool on}) async {
    calls.add('bt:$on');
    status = status.copyWith(bluetooth: on);
  }

  @override
  Future<void> setAirplaneMode({required bool on}) async {
    calls.add('airplane:$on');
    status = ConnectivityStatus(wifi: !on, bluetooth: !on);
  }
}

/// A machine with one advanced setting, so the quick menu draws *Advanced*.
class _AdvancedSettings extends QuickSettingsNotifier {
  @override
  QuickSettings build() => const QuickSettings(
    cpuCores: CpuCoresRange(min: 2, max: 16, current: 16),
  );
}

/// A lifecycle frozen in one situation.
class _FrozenController extends AppController {
  _FrozenController({
    this.state = LifecycleState.stopped,
    this.guideState = GuideSessionState.closed,
    this.hasPendingLaunch = false,
  }) : super(
         compositor: NoopCompositor(),
         process: NoProcessPort(),
         pausedStore: MemoryPausedSessionStore(),
         options: const LifecycleOptions(
           launchTimeout: Duration(milliseconds: 10),
           closeTimeout: Duration(milliseconds: 10),
         ),
       );

  @override
  final LifecycleState state;

  @override
  final GuideSessionState guideState;

  @override
  final bool hasPendingLaunch;
}

class _FakeBluetooth implements BluetoothPort {
  final calls = <String>[];

  @override
  Future<void> dispose() async {}

  @override
  Stream<BluetoothState> watch() => Stream.value(
    const BluetoothReady(
      devices: [
        BluetoothDevice(
          address: 'AA:BB:CC:DD:EE:FF',
          name: '8BitDo Pro 2',
          isGamepad: true,
          batteryPercent: 72,
        ),
        BluetoothDevice(address: '11', name: 'Headset', paired: true),
      ],
      scanning: false,
    ),
  );

  @override
  Future<void> setPowered({required bool powered}) async {}

  @override
  Future<void> startDiscovery() async => calls.add('startDiscovery');

  @override
  Future<void> stopDiscovery() async => calls.add('stopDiscovery');

  @override
  Future<void> pairAndConnect(String address) async =>
      calls.add('pairAndConnect:$address');

  @override
  Future<void> connect(String address) async => calls.add('connect:$address');

  @override
  Future<void> disconnect(String address) async =>
      calls.add('disconnect:$address');

  @override
  Future<void> remove(String address) async => calls.add('remove:$address');
}

class _FakeLogs implements LogReaderPort {
  @override
  Future<List<LogEntry>> readRecent({int maxEntries = 500}) async => [
    for (var i = 0; i < 3; i++)
      LogEntry(
        timestamp: DateTime(2026, 12, 25, 10, 0, i),
        level: LogLevel.info,
        domain: 'app',
        message: 'line $i',
      ),
  ];
}

final _apps = [
  CatalogApplicationSection(
    name: 'Apps',
    entries: [
      const MenuEntry(id: 'a', title: 'A', exec: 'a').toCatalogApplication(),
      const MenuEntry(id: 'b', title: 'B', exec: 'b').toCatalogApplication(),
    ],
  ),
];

Future<ProviderContainer> _shell({
  AppController? controller,
  bool advancedSettings = false,
  _FakeConnectivity? connectivity,
  List<CatalogSection> sections = const [],
  BluetoothPort? bluetooth,
  LogReaderPort? logs,
}) async {
  final input = ManualInputService();
  await input.start([]);
  final container = ProviderContainer(
    overrides: [
      if (advancedSettings)
        quickSettingsProvider.overrideWith(_AdvancedSettings.new),
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(controller),
      lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
      compositorWarningProvider.overrideWithValue(null),
      settingsProvider.overrideWithValue(
        const Settings(statusBar: StatusBarSettings(showClock: false)),
      ),
      assetsRootProvider.overrideWithValue('/unused'),
      sectionsProvider.overrideWithValue(sections),
      powerPortProvider.overrideWithValue(_RecordingPower()),
      connectivityPortProvider.overrideWithValue(
        connectivity ?? _FakeConnectivity(),
      ),
      if (bluetooth != null) bluetoothPortProvider.overrideWithValue(bluetooth),
      if (logs != null) logReaderPortProvider.overrideWithValue(logs),
    ],
  );
  addTearDown(container.dispose);
  addTearDown(input.dispose);
  if (controller != null) addTearDown(controller.dispose);
  container.read(shellControllerProvider.notifier);
  return container;
}

void main() {
  group('ShellController.touch', () {
    test('a first tap selects a row, a second one activates it', () async {
      final container = await _shell();
      final shell = container.read(shellControllerProvider.notifier);
      container.read(modalProvider.notifier).show(const PowerMenuState());

      shell.touch(const TouchItem(TouchArea.choice, PowerAction.powerOff));
      expect(
        container.read(modalProvider),
        const PowerMenuState(PowerAction.powerOff),
      );

      shell.touch(const TouchItem(TouchArea.choice, PowerAction.powerOff));
      expect(
        container.read(powerConfirmProvider)?.action,
        PowerAction.powerOff,
      );
    });

    test('a drawn B closes the modal', () async {
      final container = await _shell();
      container.read(modalProvider.notifier).show(const PowerMenuState());

      container
          .read(shellControllerProvider.notifier)
          .touch(const TouchKey(NavKey.b));

      expect(container.read(modalProvider), isNull);
    });

    test('a value of another surface is ignored', () async {
      final container = await _shell();
      const menu = PowerMenuState();
      container.read(modalProvider.notifier).show(menu);

      container
          .read(shellControllerProvider.notifier)
          .touch(const TouchItem(TouchArea.tile, 3));

      expect(container.read(modalProvider), menu);
    });

    test('quick menu toggle tile responds in a single tap', () async {
      final connectivity = _FakeConnectivity();
      final container = await _shell(connectivity: connectivity);
      await container.read(connectivityProvider.notifier).load();
      final shell = container.read(shellControllerProvider.notifier);
      container.read(modalProvider.notifier).show(const QuickMenuState());

      shell.touch(const TouchItem(TouchArea.choice, QuickRow.wifi));
      await pumpEventQueue();

      expect(
        (container.read(modalProvider) as QuickMenuState).selected,
        QuickRow.wifi,
      );
      expect(connectivity.calls, ['wifi:false']);
    });

    test('quick menu advanced row opens and closes in a single tap', () async {
      final container = await _shell(advancedSettings: true);
      final shell = container.read(shellControllerProvider.notifier);
      container
          .read(modalProvider.notifier)
          .show(const QuickMenuState(tab: QuickMenuTab.performance));

      shell.touch(const TouchItem(TouchArea.choice, QuickRow.advanced));
      expect(
        container.read(modalProvider),
        const QuickMenuState(
          tab: QuickMenuTab.performance,
          selected: QuickRow.advanced,
          advancedOpen: true,
        ),
      );

      shell.touch(const TouchItem(TouchArea.choice, QuickRow.advanced));
      expect(
        container.read(modalProvider),
        const QuickMenuState(
          tab: QuickMenuTab.performance,
          selected: QuickRow.advanced,
        ),
      );
    });

    test('settings sidebar category opens in a single tap', () async {
      final container = await _shell();
      final shell = container.read(shellControllerProvider.notifier);
      shell.openSettings();

      shell.touch(const TouchItem(TouchArea.settingsCategory, 4));
      final nav = container.read(settingsNavProvider);
      expect(nav.categoryIndex, 4);
      expect(nav.onContent, isTrue);
    });

    test('a tap on a line of the log selects it', () async {
      final container = await _shell(logs: _FakeLogs());
      final shell = container.read(shellControllerProvider.notifier);
      shell.openSettings();
      container.read(settingsNavProvider.notifier).openLogs();
      final viewer = container.listen(logViewerProvider, (_, _) {});
      addTearDown(viewer.close);
      await pumpEventQueue();

      shell.touch(const TouchItem(TouchArea.settingsRow, 2));
      expect(viewer.read().selectedIndex, 2);
    });

    testWidgets('one tap acts on an entry of the Controllers page', (
      tester,
    ) async {
      final bluetooth = _FakeBluetooth();
      final container = await _shell(bluetooth: bluetooth);
      final shell = container.read(shellControllerProvider.notifier);
      shell.openControllers();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: LauncherScope(
              theme: LauncherTheme(accent: Colors.cyan),
              strings: const AppStrings('en'),
              assetsRoot: '',
              child: TouchInput(
                onTouch: shell.touch,
                child: const ControllersContainer(),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(finder);
        await tester.pump();
      }

      await tap(find.byKey(const Key('bluetooth-action-card')));
      expect(bluetooth.calls, ['startDiscovery']);

      expect(find.text('72 %'), findsOneWidget);
      await tap(find.text('8BitDo Pro 2'));
      expect(bluetooth.calls.last, 'pairAndConnect:AA:BB:CC:DD:EE:FF');
      expect(
        container.read(toastProvider)?.message,
        'Device paired and connected',
      );

      await tap(find.bySemanticsLabel('Forget'));
      expect(bluetooth.calls.last, 'remove:11');
      expect(bluetooth.calls, hasLength(3));
      // Past the life of the toast.
      await tester.pump(const Duration(seconds: 5));
    });

    test('a section of the top bar opens in a single tap', () async {
      final container = await _shell(
        sections: [
          ..._apps,
          CatalogApplicationSection(
            name: 'Games',
            entries: [
              const MenuEntry(
                id: 'c',
                title: 'C',
                exec: 'c',
              ).toCatalogApplication(),
            ],
          ),
        ],
      );
      final shell = container.read(shellControllerProvider.notifier);

      shell.touch(const TouchItem(TouchArea.section, 1));
      expect(container.read(focusProvider).sectionIndex, 1);
      shell.touch(const TouchItem(TouchArea.section, 0));
      expect(container.read(focusProvider).sectionIndex, 0);
      // Not a section any more.
      shell.touch(const TouchItem(TouchArea.section, 7));
      expect(container.read(focusProvider).sectionIndex, 0);
    });

    test('the status capsule and the dock both open the quick menu', () async {
      final container = await _shell(sections: _apps);
      final shell = container.read(shellControllerProvider.notifier);

      shell.touch(const TouchKey(NavKey.quickMenu));
      await pumpEventQueue();
      expect(container.read(quickMenuProvider), isNotNull);
      shell.touch(const TouchKey(NavKey.b));
      await pumpEventQueue();
      expect(container.read(quickMenuProvider), isNull);

      final dock = container.read(focusProvider).dock;
      final button = TouchItem(
        TouchArea.dock,
        dock.indexOf(DockAction.quickMenu),
      );
      shell.touch(button);
      if (container.read(quickMenuProvider) == null) shell.touch(button);
      await pumpEventQueue();
      expect(container.read(quickMenuProvider), isNotNull);
    });

    test('home tiles stay two-tap', () async {
      final container = await _shell(sections: _apps);
      final shell = container.read(shellControllerProvider.notifier);

      shell.touch(const TouchItem(TouchArea.tile, 1));
      expect(container.read(modalProvider), isNull);
    });

    test('destructive confirmations stay two-tap', () async {
      final container = await _shell();
      final shell = container.read(shellControllerProvider.notifier);

      for (final modal in <LauncherModal>[
        const PowerConfirmState(PowerAction.powerOff),
        const CloseGameState(),
        const RemoveConfirmState(RemoveTarget.gameFolder, '/a', name: 'A'),
        SessionSwitchState(
          running: const MenuEntry(
            id: 'a',
            title: 'A',
            exec: 'a',
          ).toCatalogApplication(),
          target: const MenuEntry(
            id: 'b',
            title: 'B',
            exec: 'b',
          ).toCatalogApplication(),
        ),
      ]) {
        container.read(modalProvider.notifier).show(modal);
        final confirmValue = switch (modal) {
          PowerConfirmState() => PowerConfirmChoice.confirm,
          CloseGameState() => CloseGameChoice.close,
          RemoveConfirmState() => RemoveChoice.remove,
          SessionSwitchState() => SessionSwitchChoice.close,
          _ => throw StateError('unexpected modal'),
        };
        shell.touch(TouchItem(TouchArea.choice, confirmValue));
        expect(container.read(modalProvider), isNot(modal));
        expect(container.read(modalProvider), isNotNull);
      }
    });
  });

  group('a touch meets the same gates as a key', () {
    /// Taps the second tile; true when the cursor followed.
    Future<bool> tapsTile(_FrozenController controller) async {
      final container = await _shell(controller: controller, sections: _apps);
      container
          .read(shellControllerProvider.notifier)
          .touch(const TouchItem(TouchArea.tile, 1));
      return container.read(focusProvider).tileIndex == 1;
    }

    for (final guide in [
      GuideSessionState.acquiring,
      GuideSessionState.returning,
    ]) {
      test('nothing reacts while the Guide is ${guide.name}', () async {
        expect(await tapsTile(_FrozenController(guideState: guide)), isFalse);
      });
    }

    test('a pending launch does not hold the finger', () async {
      expect(await tapsTile(_FrozenController(hasPendingLaunch: true)), isTrue);
    });

    for (final state in [LifecycleState.starting, LifecycleState.running]) {
      test('the home stays still behind a ${state.name} application', () async {
        expect(await tapsTile(_FrozenController(state: state)), isFalse);
      });
    }

    test('a retained session leaves the home usable', () async {
      expect(
        await tapsTile(
          _FrozenController(
            state: LifecycleState.paused,
            guideState: GuideSessionState.retained,
          ),
        ),
        isTrue,
      );
    });

    test('the Guide menu takes a touch, even during a start', () async {
      for (final state in [LifecycleState.starting, LifecycleState.running]) {
        final container = await _shell(
          controller: _FrozenController(
            state: state,
            guideState: GuideSessionState.open,
          ),
          sections: _apps,
        );
        container.read(overlayProvider.notifier).show();
        final shell = container.read(shellControllerProvider.notifier);

        shell.touch(const TouchItem(TouchArea.tile, 1));
        expect(container.read(focusProvider).tileIndex, 0);
        shell.touch(const TouchItem(TouchArea.choice, OverlayChoice.home));
        expect(container.read(overlayProvider), OverlayChoice.home);
      }
    });
  });

  group('settings selection', () {
    test('a row takes the cursor only if it can hold it', () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final nav = container.read(settingsNavProvider.notifier);
      final category = kSettingsSchema.first;
      final selectable = category.selectableRowIndexesFor(const Settings());

      expect(nav.selectRow(selectable.last), isTrue);
      expect(container.read(settingsNavProvider).onContent, isTrue);
      expect(nav.selectRow(selectable.last), isFalse);
      final heading = category.rows.indexWhere((r) => r.isSectionHeading);
      if (heading >= 0) expect(nav.selectRow(heading), isFalse);

      expect(nav.selectCategory(2), isTrue);
      final state = container.read(settingsNavProvider);
      expect(state.categoryIndex, 2);
      expect(state.onContent, isFalse);
    });
  });

  group('widgets', () {
    testWidgets('Touchable reports its target, and is inert without input', (
      tester,
    ) async {
      final touched = <TouchTarget>[];
      await tester.pumpWidget(
        TouchInput(
          onTouch: touched.add,
          child: const Directionality(
            textDirection: TextDirection.ltr,
            child: Touchable(
              target: TouchKey(NavKey.b),
              child: SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      );
      await tester.tap(find.byType(SizedBox));
      expect(touched, [const TouchKey(NavKey.b)]);

      await tester.pumpWidget(
        const Touchable(
          target: TouchKey(NavKey.b),
          child: SizedBox(width: 100, height: 100),
        ),
      );
      expect(find.byType(GestureDetector), findsNothing);
    });

    testWidgets('a swipe left walks right, one step per item', (tester) async {
      final touched = <TouchTarget>[];
      await tester.pumpWidget(
        TouchInput(
          onTouch: touched.add,
          child: const Directionality(
            textDirection: TextDirection.ltr,
            child: SwipeToNavigate(
              axis: Axis.horizontal,
              step: 100,
              child: SizedBox(width: 800, height: 200),
            ),
          ),
        ),
      );
      await tester.drag(find.byType(SizedBox), const Offset(-250, 0));
      expect(touched, const [TouchKey(NavKey.right), TouchKey(NavKey.right)]);
    });
  });
}
