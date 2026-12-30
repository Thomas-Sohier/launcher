import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_bluetooth/launcher_bluetooth.dart';
import 'package:launcher_hardware/launcher_hardware.dart' as hw;
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_viewer_provider.dart';
import 'package:switch_launcher/src/features/diagnostics/application/system_health_port.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';
import 'package:switch_launcher/src/features/diagnostics/models/module_status.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/health_page.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/log_viewer_page.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/connection_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_container.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/features/settings/presentation/system_hub_section.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class _FakeConfig extends ConfigNotifier {
  _FakeConfig(this.initial);

  final Settings initial;
  final saved = <Settings>[];

  @override
  Future<LauncherConfig> build() async =>
      LauncherConfig(settings: initial, sections: const []);

  @override
  Future<void> saveSettings(Settings settings) async {
    saved.add(settings);
    state = AsyncData(LauncherConfig(settings: settings, sections: const []));
  }
}

class _CountingHealthPort implements SystemHealthPort {
  _CountingHealthPort(this.items);

  final List<HealthCheckItem> items;
  int calls = 0;

  @override
  Future<List<HealthCheckItem>> runChecks() async {
    calls++;
    return items;
  }
}

Widget _wrapSettings(
  Widget child, {
  AppStrings strings = const AppStrings('en'),
  ValueChanged<TouchTarget>? onTouch,
}) {
  Widget body = LauncherScope(
    theme: LauncherTheme(accent: const Color(0xFF38BDF8)),
    strings: strings,
    assetsRoot: '',
    child: LauncherStyleScope.settings(child: Scaffold(body: child)),
  );
  if (onTouch != null) {
    body = TouchInput(onTouch: onTouch, child: body);
  }
  return MaterialApp(home: body);
}

final _defaultView = SettingsView(
  guideBinding: Binding.defaultGuide,
  gamepadCount: 0,
);

SettingsPreview _basePreview({
  required SettingsNavState nav,
  SettingsView? view,
  Settings settings = const Settings(),
  SettingsBarStatus status = const SettingsBarStatus(),
  LibrarySummary? library,
  List<HealthCheckItem>? health,
}) => (
  nav: nav,
  view: view ?? _defaultView,
  settings: settings,
  browser: null,
  connections: null,
  wifiPage: null,
  installed: null,
  status: status,
  library: library,
  playTimes: null,
  health: health,
);

void main() {
  testWidgets(
    'RowLook.segments includes custom min=-1 value and maps editor positions',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1920, 1080)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final config = _FakeConfig(
        const Settings(home: HomeSettings(tileAspectRatio: 4 / 3)),
      );
      final container = ProviderContainer(
        overrides: [
          assetsRootProvider.overrideWithValue('/unused'),
          configProvider.overrideWith(() => config),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      container.read(shellControllerProvider.notifier).openSettings();
      final homeIdx = kSettingsSchema.indexWhere(
        (c) => c.id == SettingsCategoryId.home,
      );
      final shapeIdx = kSettingsSchema[homeIdx].rows.indexWhere(
        (r) => r.label == 'Tile shape',
      );
      container.read(settingsNavProvider.notifier)
        ..selectCategory(homeIdx)
        ..intoContent()
        ..selectRow(shapeIdx);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: SettingsContainer()),
        ),
      );
      await tester.pumpAndSettle();

      final control = tester.widget<ConsoleSegmentedControl<int>>(
        find.byType(ConsoleSegmentedControl<int>).first,
      );
      expect(control.value, -1);
      expect(control.options.map((o) => (o.value, o.label)).toList(), [
        (-1, '4:3'),
        (0, 'Square'),
        (1, 'Portrait'),
        (2, 'Wide'),
      ]);

      // Tapping Square maps segment index 1 back to editor position 0.
      await tester.tap(find.text('Square'));
      await tester.pumpAndSettle();
      expect(config.saved.single.home.tileAspectRatio, 1.0);
      await tester.pump(const Duration(seconds: 10)); // toast timer settles
    },
  );

  testWidgets(
    'SettingsFooterBar hides note on read-only sub-pages and keeps it elsewhere',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const noteText =
          'Changes apply live to the home screen and the quick menu';
      final systemIdx = kSettingsSchema.indexWhere(
        (c) => c.id == SettingsCategoryId.system,
      );
      final infoIdx = kSettingsSchema[systemIdx].rows.indexWhere(
        (r) => r.id == SettingsRowId.systemInformation,
      );
      final appearanceIdx = kSettingsSchema.indexWhere(
        (c) => c.id == SettingsCategoryId.appearance,
      );

      for (final nav in [
        SettingsNavState(
          categoryIndex: systemIdx,
          cursor: const ContentCursor(0, subPage: ActivityStatsSubPage(0)),
        ),
        SettingsNavState(
          categoryIndex: systemIdx,
          cursor: const ContentCursor(0, subPage: HealthSubPage(0)),
        ),
        SettingsNavState(
          categoryIndex: systemIdx,
          cursor: const ContentCursor(0, subPage: LogViewerSubPage(0)),
        ),
        SettingsNavState(
          categoryIndex: systemIdx,
          cursor: const ContentCursor(
            0,
            subPage: WifiNetworkSubPage.fromHub('HomeWiFi', 0),
          ),
        ),
        SettingsNavState(
          categoryIndex: systemIdx,
          cursor: ContentCursor(0, subPage: SubMenuSubPage(infoIdx)),
        ),
      ]) {
        await tester.pumpWidget(
          ProviderScope(
            child: _wrapSettings(SettingsPage(preview: _basePreview(nav: nav))),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(noteText), findsNothing, reason: '${nav.subPage}');
      }

      // Editable page keeps the footer note.
      await tester.pumpWidget(
        ProviderScope(
          child: _wrapSettings(
            SettingsPage(
              preview: _basePreview(
                nav: SettingsNavState(
                  categoryIndex: appearanceIdx,
                  cursor: const ContentCursor(0),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(noteText), findsOneWidget);
    },
  );

  testWidgets('_LearningOverlay Cancel hint emits TouchKey(NavKey.b)', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1280, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final tapped = <TouchTarget>[];
    final nav = SettingsNavState(
      categoryIndex: kSettingsSchema.indexWhere(
        (c) => c.id == SettingsCategoryId.controllers,
      ),
      cursor: const ContentCursor(0, activity: LearningButton()),
    );
    await tester.pumpWidget(
      ProviderScope(
        child: _wrapSettings(
          SettingsPage(preview: _basePreview(nav: nav)),
          onTouch: tapped.add,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancel'));
    expect(tapped, [const TouchKey(NavKey.b)]);
  });

  testWidgets(
    'HealthPage focuses and scrolls to module rows and Y refreshes both providers',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 500)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final healthPort = _CountingHealthPort(const [
        HealthCheckItem(
          service: HealthService.inputPlumber,
          status: HealthStatus.ok,
          detail: HealthStateDetail(HealthState.active),
        ),
        HealthCheckItem(
          service: HealthService.compositor,
          status: HealthStatus.ok,
          detail: HealthNameDetail('gamescope'),
        ),
        HealthCheckItem(
          service: HealthService.networkManager,
          status: HealthStatus.ok,
          detail: HealthStateDetail(HealthState.available),
        ),
        HealthCheckItem(
          service: HealthService.uPower,
          status: HealthStatus.ok,
          detail: HealthStateDetail(HealthState.available),
        ),
      ]);
      var moduleCalls = 0;
      final modules = [
        for (var i = 0; i < 6; i++)
          ModuleStatus(
            id: 'bin:mod$i',
            name: 'Module $i',
            availability: const ModuleAvailable(),
          ),
      ];
      final container = ProviderContainer(
        overrides: [
          assetsRootProvider.overrideWithValue('/unused'),
          configProvider.overrideWith(() => _FakeConfig(const Settings())),
          systemHealthPortProvider.overrideWithValue(healthPort),
          moduleStatusesProvider.overrideWith((ref) async {
            moduleCalls++;
            return modules;
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(configProvider.future);
      await container.read(systemHealthProvider.future);
      final modSub = container.listen(moduleStatusesProvider, (_, _) {});
      addTearDown(modSub.close);
      await container.read(moduleStatusesProvider.future);

      final systemIdx = kSettingsSchema.indexWhere(
        (c) => c.id == SettingsCategoryId.system,
      );
      container.read(shellControllerProvider.notifier).openSettings();
      container.read(settingsNavProvider.notifier)
        ..selectCategory(systemIdx)
        ..intoContent()
        ..openHealth();

      // Move down through all 4 health items + 6 modules = 10 selectable rows.
      for (var i = 0; i < 9; i++) {
        expect(container.read(settingsNavProvider.notifier).down(), isTrue);
      }
      expect(container.read(settingsNavProvider).rowIndex, 9);
      expect(container.read(settingsNavProvider.notifier).down(), isFalse);

      // Verify initial selectedIndex > 0 highlights the module row and scrolls it into view.
      await tester.pumpWidget(
        _wrapSettings(
          HealthPage(
            selectedIndex: 9,
            fixedItems: healthPort.items,
            fixedModules: modules,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final moduleLines = tester
          .widgetList<GroupedLine>(find.byType(GroupedLine))
          .toList();
      expect(moduleLines[9].focused, isTrue);
      expect(find.text('Module 5'), findsOneWidget);

      // NavKey.y refreshes both systemHealthProvider and moduleStatusesProvider.
      final healthBefore = healthPort.calls;
      final modulesBefore = moduleCalls;
      container.read(shellControllerProvider.notifier).navigate(NavKey.y);
      await tester.pumpAndSettle();
      await container.read(moduleStatusesProvider.future);
      expect(healthPort.calls, greaterThan(healthBefore));
      expect(moduleCalls, greaterThan(modulesBefore));
    },
  );

  testWidgets(
    'ConnectionsList renders WireGuard tunnels as ConsoleListCardRow without duplicating name',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final tapped = <TouchTarget>[];
      const entries = <ConnectionEntry>[
        TunnelEntry(
          WireGuardTunnel(
            id: 'wg-home',
            name: 'HomeVPN',
            address: '10.0.0.2',
            link: ConnectionLink.connected,
          ),
        ),
      ];
      await tester.pumpWidget(
        ProviderScope(
          child: _wrapSettings(
            const ConnectionsList(
              list: ConnectionList.wireGuard,
              fixedNav: SettingsNavState(
                cursor: ContentCursor(
                  0,
                  subPage: ConnectionsSubPage(ConnectionList.wireGuard, 0),
                ),
              ),
              fixedEntries: entries,
            ),
            onTouch: tapped.add,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ConsoleWireGuardRow), findsNothing);
      expect(find.byType(ConsoleListCardRow), findsOneWidget);
      expect(find.text('HomeVPN'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('10.0.0.2'), findsOneWidget);

      await tester.tap(find.text('Disconnect'));
      await tester.tap(find.text('Forget'));
      expect(tapped, [const TouchKey(NavKey.a), const TouchKey(NavKey.y)]);
    },
  );

  testWidgets(
    'SystemHubSection _StorageCard hides in preview, hides when empty, and deduplicates Internal',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final systemIdx = kSettingsSchema.indexWhere(
        (c) => c.id == SettingsCategoryId.system,
      );
      final systemRows = kSettingsSchema[systemIdx].rows;
      final rowKeys = [for (final _ in systemRows) GlobalKey()];

      Widget buildCard({
        required Key scopeKey,
        required SettingsPreview? preview,
        required List<hw.StorageVolume> volumes,
      }) => ProviderScope(
        key: scopeKey,
        overrides: [
          storageVolumesProvider.overrideWith((ref) async => volumes),
        ],
        child: _wrapSettings(
          SettingsRowsScope(
            rows: systemRows,
            rowKeys: rowKeys,
            structure: const SettingsStructure(
              capabilities: MachineCapabilities(hasStorageVolumes: true),
            ),
            settings: const Settings(),
            preview: preview,
            child: const SingleChildScrollView(child: SystemHubSection()),
          ),
        ),
      );

      // 1. Preview mode returns empty widget without reading live provider.
      await tester.pumpWidget(
        buildCard(
          scopeKey: const ValueKey('preview'),
          preview: _basePreview(
            nav: SettingsNavState(categoryIndex: systemIdx),
          ),
          volumes: const [
            hw.StorageVolume(
              id: 'nvme',
              device: '/dev/nvme0n1p1',
              mountPoint: '/',
              label: 'Internal',
              kind: hw.StorageVolumeKind.internal,
              totalBytes: 100000000000,
              freeBytes: 50000000000,
              removable: false,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Internal'), findsNothing);

      // 2. Empty volumes returns empty widget (no empty bordered card).
      await tester.pumpWidget(
        buildCard(
          scopeKey: const ValueKey('empty'),
          preview: null,
          volumes: const [],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Internal'), findsNothing);

      // 3. Internal volume prints "Internal" only once.
      await tester.pumpWidget(
        buildCard(
          scopeKey: const ValueKey('internal'),
          preview: null,
          volumes: const [
            hw.StorageVolume(
              id: 'nvme',
              device: '/dev/nvme0n1p1',
              mountPoint: '/',
              label: 'Internal',
              kind: hw.StorageVolumeKind.internal,
              totalBytes: 100000000000,
              freeBytes: 50000000000,
              removable: false,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Internal'), findsOneWidget);
    },
  );

  testWidgets(
    'LogViewerPage filter chips are touchable and changing filters clears keys safely',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final tapped = <TouchTarget>[];
      final entries = [
        LogEntry(
          timestamp: DateTime(2026, 12, 30, 12, 0, 2),
          level: LogLevel.error,
          domain: 'lifecycle',
          message: 'boom',
        ),
        LogEntry(
          timestamp: DateTime(2026, 12, 30, 12, 0, 1),
          level: LogLevel.info,
          domain: 'app',
          message: 'started',
        ),
      ];

      await tester.pumpWidget(
        _wrapSettings(
          LogViewerPage(
            fixedState: LogViewerState(load: LogLoadReady(entries)),
          ),
          onTouch: tapped.add,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Level: All'));
      await tester.tap(find.text('Domain: All'));
      expect(tapped, [const TouchKey(NavKey.r), const TouchKey(NavKey.right)]);

      // Switching filters should rebuild cleanly without GlobalKey collisions.
      await tester.pumpWidget(
        _wrapSettings(
          LogViewerPage(
            fixedState: LogViewerState(
              load: LogLoadReady(entries),
              levelFilter: LogLevelFilter.error,
            ),
          ),
          onTouch: tapped.add,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('boom'), findsOneWidget);
      expect(find.text('started'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'SettingsTopBar, LibraryHubSection and ConnectionsHubSection handle long labels without overflow',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1024, 720)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      const longText =
          'very-long-name-that-would-overflow-without-ellipsis-and-constraints-1234567890';

      // SettingsTopBar with long tunnel name.
      await tester.pumpWidget(
        _wrapSettings(
          const SettingsTopBar(
            title: 'System Settings with a very long title',
            fixedStatus: SettingsBarStatus(tunnel: longText),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // LibraryHubSection _CatalogueLine with long sources + last scan.
      final libIdx = kSettingsSchema.indexWhere(
        (c) => c.id == SettingsCategoryId.library,
      );
      await tester.pumpWidget(
        ProviderScope(
          child: _wrapSettings(
            SettingsPage(
              preview: _basePreview(
                nav: SettingsNavState(
                  categoryIndex: libIdx,
                  cursor: const ContentCursor(0),
                ),
                library: LibrarySummary(
                  sources: {CatalogSourceKind.steam: List.filled(42, longText)},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // ConnectionsHubSection _NearbyNetwork and _Device with long names.
      final connIdx = kSettingsSchema.indexWhere(
        (c) => c.id == SettingsCategoryId.connections,
      );
      await tester.pumpWidget(
        ProviderScope(
          child: _wrapSettings(
            SettingsPage(
              preview: _basePreview(
                nav: SettingsNavState(
                  categoryIndex: connIdx,
                  cursor: const ContentCursor(0),
                ),
                view: SettingsView(
                  guideBinding: Binding.defaultGuide,
                  gamepadCount: 0,
                  wifi: const WifiReady([WifiNetwork(ssid: longText)]),
                  bluetooth: const BluetoothReady(
                    scanning: false,
                    devices: [
                      BluetoothDevice(
                        address: 'AA:BB:CC:DD:EE:FF',
                        name: longText,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}
