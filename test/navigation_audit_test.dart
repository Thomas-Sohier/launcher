// Every screen walked with the D-pad through the real shell and the real
// widgets, at several sizes: a direction leads to what is drawn there, coming
// back returns to the same place, one frame is on screen, whole, and no key is
// silent.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/main.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/shell/shell_mode.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/audio/models/sound_effect.dart';
import 'package:switch_launcher/src/features/bluetooth/application/bluetooth_port.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_reader_port.dart';
import 'package:switch_launcher/src/features/diagnostics/application/system_health_port.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/games/application/file_browser_port.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/help/help_bubble_state.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/network/application/wifi_port.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_port.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/overlay/presentation/pause_overlay.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_exit_confirm_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/phone_import_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/features/update/models/release_notes_state.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/connectivity_providers.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';

import 'support/bundled_fonts.dart';

class _Config extends ConfigNotifier {
  _Config(this.settings, this.applications);
  final Settings settings;
  final int applications;

  @override
  Future<LauncherConfig> build() async => LauncherConfig(
    settings: settings,
    sections: [
      MenuSection(
        name: 'Apps',
        entries: [
          for (var i = 0; i < applications; i++)
            MenuEntry(id: 'app$i', title: 'App $i', exec: 'app$i'),
        ],
      ),
    ],
  );

  @override
  Future<void> saveSettings(Settings next) async =>
      state = AsyncData(state.requireValue.withSettings(next));
}

class _Bluetooth extends UnsupportedBluetooth {
  final removed = <String>[];

  @override
  Future<void> remove(String address) async => removed.add(address);

  @override
  Stream<BluetoothState> watch() => Stream.value(
    const BluetoothReady(
      scanning: false,
      devices: [
        BluetoothDevice(
          address: '1',
          name: 'Pad 1',
          paired: true,
          connected: true,
          isGamepad: true,
        ),
        BluetoothDevice(address: '2', name: 'Pad 2', paired: true),
        BluetoothDevice(address: '3', name: 'Headset', paired: true),
        BluetoothDevice(address: '4', name: 'Unknown'),
      ],
    ),
  );
}

class _Wifi extends UnsupportedWifi {
  const _Wifi();

  @override
  Stream<WifiState> watch() => Stream.value(
    const WifiReady([
      WifiNetwork(ssid: 'Home', saved: true, link: ConnectionLink.connected),
      WifiNetwork(ssid: 'Work', saved: true),
      WifiNetwork(ssid: 'Cafe', security: WifiSecurity.open),
      WifiNetwork(ssid: 'Next'),
    ]),
  );

  @override
  Stream<WifiDetails> watchDetails(String ssid) =>
      Stream.value(const WifiDetails());
}

class _WireGuard extends UnsupportedWireGuard {
  const _WireGuard();

  @override
  Stream<WireGuardState> watch() => Stream.value(
    const WireGuardReady([
      WireGuardTunnel(id: 'a', name: 'home', link: ConnectionLink.connected),
      WireGuardTunnel(id: 'b', name: 'office'),
    ]),
  );
}

class _Radios extends UnsupportedConnectivity {
  const _Radios();

  static const _status = ConnectivityStatus(wifi: true, bluetooth: true);

  @override
  Future<ConnectivityStatus> read() async => _status;
  @override
  Stream<ConnectivityStatus> watch() => Stream.value(_status);
}

class _Quick extends UnsupportedQuickSettings {
  const _Quick();

  @override
  Future<QuickSettings> read() async => const QuickSettings(
    brightness: .5,
    volume: .5,
    profiles: ['low-power', 'balanced', 'performance', 'custom'],
    profile: 'balanced',
    cpuCores: CpuCoresRange(min: 2, max: 16, current: 16),
  );
}

class _Logs implements LogReaderPort {
  const _Logs();

  @override
  Future<List<LogEntry>> readRecent({int maxEntries = 500}) async => [
    for (var i = 0; i < 40; i++)
      LogEntry(
        timestamp: DateTime(2026, 12, 25, 10, 0, i),
        level: LogLevel.info,
        domain: i.isEven ? 'app' : 'input',
        message: 'line $i',
      ),
  ];
}

class _Health implements SystemHealthPort {
  const _Health();

  @override
  Future<List<HealthCheckItem>> runChecks() async => [
    for (final service in HealthService.values)
      HealthCheckItem(
        service: service,
        status: HealthStatus.ok,
        detail: const HealthStateDetail(HealthState.active),
      ),
  ];
}

class _Files extends UnsupportedFileBrowser {
  const _Files();

  @override
  Future<List<String>> roots() async => const ['/home', '/media'];

  @override
  Future<List<String>> applicationRoots() => roots();

  @override
  Future<List<String>> subfolders(String folder, {bool hidden = false}) async =>
      folder.split('/').length > 3
      ? const []
      : [for (var i = 0; i < 12; i++) '$folder/folder$i'];

  @override
  Future<List<String>> images(String folder) async => const [];

  @override
  Future<List<String>> applications(String folder) async => const [];
}

const _update = AvailableUpdate(
  version: '9.0.0',
  tagName: 'v9.0.0',
  notes: '- one\n- two',
  downloadUrl: 'https://example.invalid/a',
  sha256Url: 'https://example.invalid/b',
);

CatalogApplication _app(int i) => CatalogApplicationAdapter(
  namespace: 'local',
  sourceId: 'app$i',
  source: const CatalogSource(kind: CatalogSourceKind.manual),
  title: 'App $i',
  launchSpec: ApplicationLaunchSpec(executable: 'app$i'),
);

class _Sounds extends SoundEffects {
  final played = <SoundEffect>[];

  @override
  void play(SoundEffect effect) => played.add(effect);
}

const _keys = [
  NavKey.up,
  NavKey.down,
  NavKey.left,
  NavKey.right,
  NavKey.a,
  NavKey.b,
  NavKey.x,
  NavKey.y,
  NavKey.l,
  NavKey.r,
  NavKey.l2,
  NavKey.r2,
  NavKey.plus,
  NavKey.minus,
];

/// A focus frame: where it is on screen, and in the page once scrolled back.
typedef _Frame = ({Rect screen, Rect page, bool whole});

class _Audit {
  _Audit(this.tester, this.container, this.sounds, this.where);

  final WidgetTester tester;
  final ProviderContainer container;
  final _Sounds sounds;
  final String where;
  final problems = <String>[];

  ShellController get shell => container.read(shellControllerProvider.notifier);
  SettingsNavNotifier get settings =>
      container.read(settingsNavProvider.notifier);

  Future<void> settle() async {
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  /// The frames of what is on top: a modal hides those of the page behind it.
  List<_Frame> frames() {
    final found = <_Frame>[];
    final root = [
      ...find.byType(LauncherApp).evaluate(),
      ...find.byType(GuideOverlayContent).evaluate(),
      ...find.byType(ModalPanel).evaluate(),
      ...find.byType(VirtualKeyboard).evaluate(),
    ].last;
    void visit(Element element) {
      final widget = element.widget;
      if (widget is Offstage && widget.offstage) return;
      final focused = switch (widget) {
        FocusFrame(:final active) => active,
        DecoratedBox(decoration: BoxDecoration(border: ConsoleFocusBorder())) =>
          true,
        _ => false,
      };
      if (focused) {
        found.add(_frame(element));
        return;
      }
      element.visitChildElements(visit);
    }

    root.visitChildElements(visit);
    return found;
  }

  _Frame _frame(Element element) {
    final box = element.renderObject! as RenderBox;
    final rect = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
    var visible = Offset.zero & tester.view.physicalSize;
    var scrolled = Offset.zero;
    element.visitAncestorElements((ancestor) {
      if (ancestor case StatefulElement(:final ScrollableState state)) {
        final port = state.context.findRenderObject()! as RenderBox;
        visible = visible.intersect(
          port.localToGlobal(Offset.zero) & port.size,
        );
        final offset = state.position.pixels;
        scrolled += state.position.axis == Axis.vertical
            ? Offset(0, offset)
            : Offset(offset, 0);
      }
      return true;
    });
    final inside = visible.inflate(1);
    // A block taller than the page (the health of the services at 150%) can
    // only fill it.
    final fills =
        rect.top <= inside.top + 2 && rect.bottom >= inside.bottom - 2;
    return (
      screen: rect,
      page: rect.shift(scrolled),
      whole:
          fills ||
          inside.contains(rect.topLeft) && inside.contains(rect.bottomRight),
    );
  }

  void check(String at) {
    // Behind the scrim of the file browser, the page keeps its own frame.
    final now = container.read(filePanelProvider) == null
        ? frames()
        : frames().skip(1).toList();
    if (now.length != 1) {
      problems.add(
        '$at: ${now.length} frames ${[for (final f in now) f.screen]}',
      );
    }
    for (final frame in now) {
      if (!frame.whole) problems.add('$at: cut at ${frame.screen}');
    }
  }

  /// The grid of tiles draws its own window of lines, without a scroll
  /// position: its place is the tile, in lines and columns.
  Rect? get place {
    final focus = container.read(focusProvider);
    if (focus.isFolderOpen &&
        container.read(shellControllerProvider) == ShellMode.home) {
      return Offset(
            (focus.tileIndex % focus.tilesPerRow).toDouble(),
            (focus.tileIndex ~/ focus.tilesPerRow).toDouble(),
          ) &
          const Size(.5, .5);
    }
    final page = frames().lastOrNull?.page;
    // Scroll offsets come with rounding errors.
    return page == null
        ? null
        : Rect.fromLTRB(
            page.left.roundToDouble(),
            page.top.roundToDouble(),
            page.right.roundToDouble(),
            page.bottom.roundToDouble(),
          );
  }

  Future<Rect?> press(NavKey key, String at) async {
    sounds.played.clear();
    shell.navigate(key);
    await settle();
    if (sounds.played.isEmpty) problems.add('$at: ${key.name} is silent');
    check('$at ${key.name}');
    return place;
  }

  /// Down the page, along each line, then back up the same way.
  /// [loops]: the list goes from its end back to its start.
  /// [column]: left and right do something else there.
  Future<void> walk(
    String name, {
    int limit = 60,
    bool loops = false,
    bool column = false,
  }) async {
    check(name);
    final trail = <Rect?>[place];
    for (var i = 0; i < limit; i++) {
      final at = '$name #$i';
      final line = <Rect?>[place];
      for (var j = 0; j < 12 && !column; j++) {
        final before = place;
        final next = await press(NavKey.right, at);
        if (next == before || next == null || before == null) break;
        if (next.center.dy > before.bottom) {
          // The grid goes on with the next line, as a text does.
          await press(NavKey.left, at);
          break;
        }
        if (next.center.dx <= before.center.dx) {
          problems.add('$at: right goes $before -> $next');
        }
        line.add(next);
      }
      for (var j = line.length - 2; j >= 0; j--) {
        final back = await press(NavKey.left, at);
        if (back != line[j]) {
          problems.add('$at: right then left ${line[j]} -> $back');
        }
      }
      // From the end of the line and back: the way up returns there.
      for (var j = 1; j < line.length; j++) {
        await press(NavKey.right, at);
      }
      final end = place;
      final below = await press(NavKey.down, at);
      if (below != end) {
        final back = await press(NavKey.up, at);
        if (back != end) problems.add('$at: down then up $end -> $back');
      }
      for (var j = 1; j < line.length; j++) {
        await press(NavKey.left, at);
      }
      final before = place;
      final next = await press(NavKey.down, at);
      if (next == before || trail.contains(next)) {
        break;
      }
      if (before != null &&
          next != null &&
          next.center.dy <= before.center.dy &&
          !(loops && next.top <= trail.first!.top)) {
        problems.add('$at: down goes $before -> $next');
      }
      trail.add(next);
    }
  }
}

Future<_Audit> _open(
  WidgetTester tester,
  Size size,
  double scale, {
  int applications = 15,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final input = ManualInputService();
  await input.start([]);
  input.setDevices(const [
    InputDeviceInfo(
      eventPath: '/dev/input/event1',
      name: 'Built-in pad',
      isGamepad: true,
    ),
    InputDeviceInfo(
      eventPath: '/dev/input/event2',
      name: 'Pad 1',
      isGamepad: true,
    ),
  ]);
  final sounds = _Sounds();
  final container = ProviderContainer(
    overrides: [
      bootstrapProvider.overrideWith((ref) async {}),
      inputServiceProvider.overrideWithValue(input),
      appControllerProvider.overrideWithValue(null),
      lifecycleSnapshotProvider.overrideWithValue(const AsyncData(null)),
      compositorWarningProvider.overrideWithValue(null),
      soundEffectsProvider.overrideWithValue(sounds),
      assetsRootProvider.overrideWithValue('/unused'),
      configProvider.overrideWith(
        () => _Config(
          Settings(
            uiScale: scale,
            animations: false,
            statusBar: const StatusBarSettings(showClock: false),
            sources: const SourcesSettings(
              gameFolders: ['/games', '/media/games'],
            ),
            home: const HomeSettings(
              gridColumns: 5,
              rowLimit: 6,
              favoriteEntries: ['local:app1', 'local:app2'],
            ),
          ),
          applications,
        ),
      ),
      launchHistoryStoreProvider.overrideWithValue(
        MemoryLaunchHistoryStore(['local:app1', 'local:app2']),
      ),
      playTimeStoreProvider.overrideWithValue(
        MemoryPlayTimeStore({
          for (var i = 0; i < 6; i++) 'local:app$i': Duration(hours: i + 1),
        }),
      ),
      bluetoothPortProvider.overrideWithValue(_Bluetooth()),
      wifiPortProvider.overrideWithValue(const _Wifi()),
      wireGuardPortProvider.overrideWithValue(const _WireGuard()),
      connectivityPortProvider.overrideWithValue(const _Radios()),
      quickSettingsPortProvider.overrideWithValue(const _Quick()),
      fileBrowserPortProvider.overrideWithValue(const _Files()),
      installedApplicationsProvider.overrideWithValue(
        AsyncData(
          ValueList([
            for (var i = 20; i < 30; i++)
              InstalledApplication(
                kind: CatalogSourceKind.flatpak,
                application: SourceApplication(
                  sourceId: 'org.app$i',
                  title: 'Installed $i',
                  launchSpec: ApplicationLaunchSpec(executable: 'app$i'),
                ),
              ),
          ]),
        ),
      ),
      logReaderPortProvider.overrideWithValue(const _Logs()),
      systemHealthPortProvider.overrideWithValue(const _Health()),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await input.dispose();
  });
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const LauncherApp()),
  );
  final audit = _Audit(
    tester,
    container,
    sounds,
    '${size.width.toInt()}x${size.height.toInt()} at $scale',
  );
  await audit.settle();
  await audit.settle();
  return audit;
}

void main() {
  setUpAll(loadBundledFonts);

  group('B returns to where one came from:', () {
    Future<void> check(
      WidgetTester tester,
      Future<void> Function(_Audit a, FocusNotifier focus) body,
    ) async {
      final a = await _open(tester, const Size(1920, 1080), 1);
      await body(a, a.container.read(focusProvider.notifier));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
    }

    testWidgets('the library, from the dock and from a tile', (tester) async {
      await check(tester, (a, focus) async {
        FocusState state() => a.container.read(focusProvider);
        final library = state().dock.indexOf(DockAction.library);
        focus.selectDock(library);
        a.shell.navigate(NavKey.a);
        expect(state().currentFolder, isA<AllSoftwareFolder>());
        a.shell.navigate(NavKey.b);
        expect(state().isDockRegion, isTrue);
        expect(state().dockIndex, library);

        expect(focus.selectTile(1), isTrue);
        a.shell.navigate(NavKey.minus);
        await a.settle();
        expect(state().currentFolder, isA<AllSoftwareFolder>());
        // Nothing searched: the row again, on the same tile.
        a.shell.navigate(NavKey.b);
        await a.settle();
        expect(state().isFolderOpen, isFalse);
        expect(state().isTilesRegion, isTrue);
        expect(state().tileIndex, 1);
      });
    });

    testWidgets('the Controllers page, from Settings', (tester) async {
      await check(tester, (a, focus) async {
        final index = kSettingsSchema.indexWhere(
          (c) => c.title == 'Controllers',
        );
        final row = kSettingsSchema[index].rows.indexWhere(
          (r) => r.label == 'Connected controllers',
        );
        ShellMode mode() => a.container.read(shellControllerProvider);
        a.shell.openSettings();
        a.settings
          ..selectCategory(index)
          ..intoContent()
          ..selectRow(row);
        a.shell.navigate(NavKey.a);
        expect(mode(), ShellMode.controllers);
        a.shell.navigate(NavKey.b);
        expect(mode(), ShellMode.settings);
        final nav = a.container.read(settingsNavProvider);
        expect((nav.categoryIndex, nav.rowIndex), (index, row));

        // From the dock, home as before.
        a.shell.navigate(NavKey.b);
        a.shell.navigate(NavKey.b);
        expect(mode(), ShellMode.home);
        a.shell
          ..openControllers()
          ..navigate(NavKey.b);
        expect(mode(), ShellMode.home);
      });
    });
  });

  testWidgets('the grid keeps its column through a shorter line', (
    tester,
  ) async {
    // Seven tiles in lines of five: the last line has two.
    final a = await _open(tester, const Size(1920, 1080), 1, applications: 7);
    a.container.read(focusProvider.notifier).openLibrary();
    await a.settle();
    int tile() => a.container.read(focusProvider).tileIndex;
    for (var i = 0; i < 4; i++) {
      a.shell.navigate(NavKey.right);
    }
    expect(tile(), 4);
    a.shell.navigate(NavKey.down);
    expect(tile(), 6);
    a.shell.navigate(NavKey.up);
    expect(tile(), 4);
    // Moved meanwhile: the column is the one of the cursor again.
    a.shell
      ..navigate(NavKey.down)
      ..navigate(NavKey.left)
      ..navigate(NavKey.up);
    expect(tile(), 0);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a list of one row bumps', (tester) async {
    final a = await _open(tester, const Size(1920, 1080), 1);
    a.container.read(modalProvider.notifier).show(SwitchGameState([_app(1)]));
    a.sounds.played.clear();
    a.shell
      ..navigate(NavKey.down)
      ..navigate(NavKey.up);
    expect(a.sounds.played, [SoundEffect.boundary, SoundEffect.boundary]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('left of the first profile, the categories', (tester) async {
    final a = await _open(tester, const Size(1920, 1080), 1);
    a.shell.openGameConfig(
      game: a.container.read(catalogApplicationsProvider).first,
    );
    final nav = a.container.read(gameConfigNavProvider.notifier)
      ..selectScope(null)
      ..focusArea(GameConfigArea.scope);
    a.sounds.played.clear();
    a.shell.navigate(NavKey.left);
    expect(
      a.container.read(gameConfigNavProvider).area,
      GameConfigArea.categories,
    );
    expect(a.sounds.played, [SoundEffect.move]);
    expect(nav.enterContent(), isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('down from the profiles, back where the cursor came from', (
    tester,
  ) async {
    final a = await _open(tester, const Size(1920, 1080), 1);
    a.shell.openGameConfig(
      game: a.container.read(catalogApplicationsProvider).first,
    );
    GameConfigArea area() => a.container.read(gameConfigNavProvider).area;
    a.shell.navigate(NavKey.up);
    expect(area(), GameConfigArea.scope);
    // Choosing a profile on the way changes nothing to it.
    a.shell
      ..navigate(NavKey.right)
      ..navigate(NavKey.down);
    expect(area(), GameConfigArea.categories);

    a.shell
      ..navigate(NavKey.right)
      ..navigate(NavKey.up);
    expect(area(), GameConfigArea.scope);
    a.shell.navigate(NavKey.down);
    expect(area(), GameConfigArea.content);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a category of Settings opens on the row it was left on', (
    tester,
  ) async {
    final a = await _open(tester, const Size(1920, 1080), 1);
    SettingsNavState nav() => a.container.read(settingsNavProvider);
    a.shell.openSettings();
    a.settings.selectCategory(
      kSettingsSchema.indexWhere((c) => c.title == 'Home'),
    );
    a.shell.navigate(NavKey.right);
    final first = nav().rowIndex;
    a.shell
      ..navigate(NavKey.down)
      ..navigate(NavKey.down);
    final row = nav().rowIndex;
    expect(row, isNot(first));

    // By the sidebar, through another category.
    a.shell
      ..navigate(NavKey.b)
      ..navigate(NavKey.down)
      ..navigate(NavKey.up)
      ..navigate(NavKey.a);
    expect(nav().rowIndex, row);
    // From one category to the next.
    a.shell
      ..navigate(NavKey.r)
      ..navigate(NavKey.l);
    expect(nav().rowIndex, row);

    // Settings opened again starts over.
    a.shell
      ..leaveSettings()
      ..openSettings();
    a.settings.selectCategory(
      kSettingsSchema.indexWhere((c) => c.title == 'Home'),
    );
    a.shell.navigate(NavKey.right);
    expect(nav().rowIndex, first);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('Controllers: Y asks before forgetting a device, X searches', (
    tester,
  ) async {
    final a = await _open(tester, const Size(1920, 1080), 1);
    final removed =
        (a.container.read(bluetoothPortProvider) as _Bluetooth).removed;
    a.shell.openControllers();
    await a.settle();
    final items = a.container.read(controllersItemsProvider);
    a.container
        .read(controllersNavigationProvider.notifier)
        .select(
          items.indexWhere(
            (i) => i is BluetoothDeviceItem && i.device.address == '2',
          ),
        );

    a.shell.navigate(NavKey.x);
    await a.settle();
    expect(a.container.read(modalProvider), isNull);
    expect(removed, isEmpty);

    a.shell.navigate(NavKey.y);
    await a.settle();
    expect(find.byType(ModalPanel), findsOneWidget);
    // Cancel is selected.
    a.shell.navigate(NavKey.a);
    await a.settle();
    expect(find.byType(ModalPanel), findsNothing);
    expect(removed, isEmpty);
    expect(a.container.read(shellControllerProvider), ShellMode.controllers);

    a.shell
      ..navigate(NavKey.y)
      ..navigate(NavKey.down)
      ..navigate(NavKey.a);
    await a.settle();
    expect(removed, ['2']);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the file browser turns pages with L2 and R2', (tester) async {
    final a = await _open(tester, const Size(1920, 1080), 1);
    a.shell.openSettings();
    final panel = a.container.read(filePanelProvider.notifier);
    unawaited(panel.open(FolderPicker.gameFolder));
    await a.settle();
    a.shell.navigate(NavKey.a);
    await a.settle();
    int row() => a.container.read(filePanelProvider)!.selected;
    a.shell.navigate(NavKey.l2);
    expect(row(), 0);
    a.shell.navigate(NavKey.r2);
    expect(row(), 5);
    a.shell
      ..navigate(NavKey.r2)
      ..navigate(NavKey.r2);
    expect(row(), a.container.read(filePanelProvider)!.rowCount - 1);
    // The page behind words nothing meanwhile: its keys do not act.
    expect(a.container.read(settingsHintsProvider), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  group('no key is silent:', () {
    late _Audit a;
    void settings(String category, [String? row]) {
      a.shell.openSettings();
      final index = kSettingsSchema.indexWhere((c) => c.title == category);
      a.settings.selectCategory(index);
      if (row == null) return;
      a.settings
        ..intoContent()
        ..selectRow(
          kSettingsSchema[index].rows.indexWhere((r) => r.label == row),
        );
    }

    void page(String category, String row) {
      settings(category, row);
      a.shell.navigate(NavKey.a);
    }

    FocusNotifier focus() => a.container.read(focusProvider.notifier);
    final contexts = <String, void Function()>{
      'home': () {},
      'dock': () => focus().selectDock(0),
      'all software': () => focus().openLibrary(),
      'sidebar': () => settings('Audio'),
      'switch': () => settings('Audio', 'Mute microphone'),
      'list': () => settings('Appearance', 'Tile shape'),
      'list being set': () => page('Appearance', 'Tile shape'),
      'colours being set': () => page('Appearance', 'Accent colour'),
      'applications': () {
        settings('Applications');
        a.settings.intoContent();
      },
      'application': () {
        settings('Applications');
        a.settings
          ..intoContent()
          ..selectRow(1);
        a.shell.navigate(NavKey.a);
      },
      'add application': () {
        settings('Applications');
        a.settings.intoContent();
        a.shell.navigate(NavKey.a);
      },
      'connections': () => settings('Connections', 'Wi-Fi'),
      'networks': () => page('Connections', 'Wi-Fi networks'),
      'devices': () => page('Connections', 'Bluetooth devices'),
      'tunnels': () => page('Connections', 'WireGuard tunnels'),
      'folders': () => page('Library', 'Game folders'),
      'browser': () => page('Library', 'Add a game folder…'),
      'statistics': () => page('Profile', 'Activity statistics'),
      'health': () => page('System', 'System health'),
      'logs': () => page('System', 'Logs'),
      'information': () => page('System', 'System information'),
      'embedded profile': () => page('Library', 'Global game configuration'),
      'controllers': () => a.shell.openControllers(),
      'profile': () => a.shell.openGameConfig(
        game: a.container.read(catalogApplicationsProvider).first,
      ),
      'guide': () => a.container.read(overlayProvider.notifier).show(),
      'quick menu': () => a.shell.navigate(NavKey.quickMenu),
      'keyboard': () {
        settings('Profile', 'Name');
        a.shell.navigate(NavKey.a);
      },
    };
    for (final MapEntry(key: name, value: open) in contexts.entries) {
      testWidgets(name, (tester) async {
        final silent = <String>[];
        for (final key in _keys) {
          a = await _open(tester, const Size(1920, 1080), 1);
          open();
          await a.settle();
          await a.settle();
          a.sounds.played.clear();
          a.shell.navigate(key);
          await a.settle();
          if (a.sounds.played.isEmpty) silent.add(key.name);
          // Back home, whatever that opened.
          a.container.read(modalProvider.notifier).hide();
          a.container.read(overlayProvider.notifier).hide();
          for (var i = 0; i < 8; i++) {
            final here = (
              a.container.read(shellControllerProvider),
              a.container.read(focusProvider).isFolderOpen,
            );
            if (here == (ShellMode.home, false) &&
                a.container.read(textEntryProvider) == null) {
              break;
            }
            a.shell.navigate(NavKey.b);
            await a.settle();
          }
          expect(
            a.container.read(shellControllerProvider),
            ShellMode.home,
            reason: '${key.name} then B',
          );
          await tester.pumpWidget(const SizedBox());
          a.container.dispose();
        }
        await tester.pump(const Duration(seconds: 10));
        expect(silent, isEmpty);
      });
    }
  });

  for (final (size, scale) in const [
    (Size(1920, 1080), 1.0),
    (Size(1920, 1080), 1.3),
    (Size(1920, 1080), 1.5),
    (Size(1280, 720), 1.5),
  ]) {
    Future<void> audit(
      WidgetTester tester,
      Future<void> Function(_Audit a) body,
    ) async {
      final a = await _open(tester, size, scale);
      await body(a);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 10));
      expect(tester.takeException(), isNull);
      expect(a.problems.toSet().take(40).join('\n'), isEmpty);
    }

    group('${size.width.toInt()}x${size.height.toInt()} at $scale', () {
      testWidgets('home and all software', (tester) async {
        await audit(tester, (a) async {
          await a.walk('home');
          a.shell.navigate(NavKey.up);
          await a.settle();
          a.shell.navigate(NavKey.minus);
          await a.settle();
          a.shell.navigate(NavKey.b);
          await a.settle();
          a.shell
            ..navigate(NavKey.down)
            ..navigate(NavKey.a);
          await a.settle();
          await a.walk('all software');
        });
      });

      testWidgets('controllers', (tester) async {
        await audit(tester, (a) async {
          a.shell.openControllers();
          await a.settle();
          await a.walk('controllers');
        });
      });

      testWidgets('settings', (tester) async {
        await audit(tester, (a) async {
          a.shell.openSettings();
          await a.settle();
          for (var i = 0; i < kSettingsSchema.length; i++) {
            if (!a.settings.selectCategory(i) && i > 0) continue;
            await a.settle();
            a.check('sidebar ${kSettingsSchema[i].title}');
            a.shell.navigate(NavKey.right);
            await a.settle();
            await a.walk(kSettingsSchema[i].title);
            a.settings.selectCategory(i);
            for (var k = 0; k < 3; k++) {
              if (a.container.read(settingsNavProvider).onContent) {
                a.shell.navigate(NavKey.b);
              }
            }
            await a.settle();
          }
        });
      });

      testWidgets('settings sub-pages', (tester) async {
        await audit(tester, (a) async {
          a.shell.openSettings();
          await a.settle();
          Future<void> page(String category, String label) async {
            final index = kSettingsSchema.indexWhere(
              (c) => c.title == category,
            );
            final row = kSettingsSchema[index].rows.indexWhere(
              (r) => r.label == label,
            );
            expect(row, isNonNegative, reason: label);
            a.settings
              ..selectCategory(index)
              ..intoContent();
            a.settings.selectRow(row);
            expect(
              a.container.read(settingsNavProvider).rowIndex,
              row,
              reason: label,
            );
            await a.settle();
            final from = a.place;
            await a.press(NavKey.a, label);
            await a.settle();
            await a.walk(label, column: label == 'Logs');
            final back = await a.press(NavKey.b, label);
            if (back != from) {
              a.problems.add('$label: B goes back to $back, not $from');
            }
            a.shell.navigate(NavKey.b);
            await a.settle();
          }

          await page('Profile', 'Activity statistics');
          await page('Library', 'Game folders');
          await page('Library', 'Add a game folder…');
          await page('Library', 'Global game configuration');
          await page('Connections', 'Wi-Fi networks');
          await page('Connections', 'Bluetooth devices');
          await page('Connections', 'WireGuard tunnels');
          await page('System', 'System information');
          await page('System', 'System health');
          await page('System', 'Logs');
          await page('Controllers', 'Connected controllers');

          // The list of applications: its first row adds one, the others open
          // the page of theirs.
          final index = kSettingsSchema.indexWhere((c) => c.listsApplications);
          for (final row in [0, 1, 6]) {
            a.settings
              ..selectCategory(index)
              ..intoContent()
              ..selectRow(row);
            await a.settle();
            final from = a.place;
            await a.press(NavKey.a, 'application $row');
            await a.walk('application $row');
            final back = await a.press(NavKey.b, 'application $row');
            if (back != from) {
              a.problems.add('application $row: B goes to $back, not $from');
            }
          }
          a.shell.navigate(NavKey.b);
          await a.settle();

          // A saved network, opened from the list.
          a.settings.selectCategory(
            kSettingsSchema.indexWhere((c) => c.title == 'Connections'),
          );
          a.settings.intoContent();
          a.settings
            ..openConnections(ConnectionList.wifi)
            ..selectRow(
              a.container
                  .read(connectionEntriesProvider(ConnectionList.wifi))
                  .indexWhere((entry) => entry is WifiEntry),
            );
          await a.settle();
          final from = a.place;
          await a.press(NavKey.x, 'network');
          await a.walk('network');
          final back = await a.press(NavKey.b, 'network');
          if (back != from) {
            a.problems.add('network: B goes back to $back, not $from');
          }
        });
      });

      testWidgets('quick menu', (tester) async {
        await audit(tester, (a) async {
          a.shell.navigate(NavKey.quickMenu);
          await a.settle();
          for (final tab in ['controls', 'graphics', 'performance']) {
            await a.walk('quick $tab', loops: true);
            a.shell.navigate(NavKey.r);
            await a.settle();
          }
        });
      });

      testWidgets('dialogs', (tester) async {
        await audit(tester, (a) async {
          final network = WifiNetwork(
            ssid: 'Home',
            saved: true,
            link: ConnectionLink.connected,
            bands: WifiBand.values.toSet(),
          );
          Future<void> modals(List<LauncherModal> list) async {
            for (final modal in list) {
              a.container.read(modalProvider.notifier).show(modal);
              await a.settle();
              await a.walk('${modal.runtimeType}', loops: true);
            }
          }

          await modals([
            const PowerMenuState(),
            const PowerConfirmState(PowerAction.powerOff),
            OptionsMenuState(node: _app(1), canClose: true),
            SessionSwitchState(running: _app(1), target: _app(2)),
            const SessionExitConfirmState(
              runningTitle: 'App 1',
              reason: SessionExitReason.desktopMode,
            ),
          ]);
          a.container.read(modalProvider.notifier).hide();
          a.container.read(overlayProvider.notifier).show();
          await a.settle();
          await a.walk('guide', loops: true);
          await modals([
            const CloseGameState(),
            SwitchGameState([_app(1), _app(2), _app(3)]),
            SwitchGameState([_app(1)]),
          ]);
          a.container.read(modalProvider.notifier).hide();
          a.container.read(overlayProvider.notifier).hide();
          a.shell.openSettings();
          await a.settle();
          await modals([
            const RemoveConfirmState(
              RemoveTarget.gameFolder,
              '/games',
              name: '/games',
            ),
            WifiBandState.of(network),
          ]);
        });
      });

      // Windows without a list: every key answers, B closes.
      testWidgets('windows to read', (tester) async {
        await audit(tester, (a) async {
          a.shell.openSettings();
          await a.settle();
          for (final modal in <LauncherModal>[
            const ReleaseNotesState(_update),
            const PhoneImportState(),
            const HelpBubbleState('Title', <String>[]),
          ]) {
            for (final key in _keys) {
              a.container.read(modalProvider.notifier).show(modal);
              a.sounds.played.clear();
              a.shell.navigate(key);
              if (a.sounds.played.isEmpty) {
                a.problems.add('$modal: ${key.name} is silent');
              }
              await a.settle();
            }
            a.container.read(modalProvider.notifier).show(modal);
            a.shell.navigate(NavKey.b);
            expect(a.container.read(modalProvider), isNull);
          }
        });
      });

      testWidgets('keyboard', (tester) async {
        await audit(tester, (a) async {
          a.shell.openSettings();
          await a.settle();
          unawaited(
            a.container
                .read(textEntryProvider.notifier)
                .open(const TextEntryRequest(title: 'Name', initialText: 'ab')),
          );
          await a.settle();
          a.check('keyboard');
          for (var line = 0; line < 6; line++) {
            for (var i = 0; i < 13; i++) {
              await a.press(NavKey.right, 'keyboard $line');
            }
            await a.press(NavKey.down, 'keyboard $line');
          }
          for (final key in _keys) {
            if (key == NavKey.a || key == NavKey.b || key == NavKey.plus) {
              continue;
            }
            await a.press(key, 'keyboard');
          }
        });
      });

      testWidgets('game configuration', (tester) async {
        await audit(tester, (a) async {
          final game = a.container.read(catalogApplicationsProvider).first;
          a.shell.openGameConfig(game: game);
          await a.settle();
          for (final category in GameConfigCategory.values) {
            a.container
                .read(gameConfigNavProvider.notifier)
                .selectCategory(category.index);
            a.container.read(gameConfigNavProvider.notifier).enterContent();
            await a.settle();
            await a.walk('game config ${category.name}');
          }
        });
      });
    });
  }
}
