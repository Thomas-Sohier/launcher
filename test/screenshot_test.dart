// Headless UI capture ("front" preview) — renders the real widget tree and
// writes PNG goldens. Run with:
//   flutter test --update-goldens test/screenshot_test.dart
// The PNGs land in test/goldens/. References are updated only with --update-goldens.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_moonlight/launcher_moonlight.dart';
import 'package:switch_launcher/src/app/routes/route_containers.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/features/games/models/game_folders_panel.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/features/network/application/network_port.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/options/presentation/options_menu.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/presentation/power_confirm_dialog.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/features/session_switch/application/session_switch_provider.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/notifications/toast_layer.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

/// Where generated test art is written; entries point their `icon` here.
final String _artDir = '${Directory.current.path}/test/fixtures/art';

/// The instant the captures are frozen at: the status bar clock and the
/// "paused for" header both read it.
final DateTime _kNow = DateTime(2026, 10, 22, 15, 7);

/// Metadata for a fake app: id, title, badge, and two gradient colours used to
/// paint a stand-in cover so tiles look like real art (not flat placeholders).
class _App {
  const _App(this.id, this.title, this.badge, this.a, this.b);
  final String id;
  final String title;
  final String? badge;
  final Color a;
  final Color b;
}

const List<_App> _media = [
  _App('retroarch', 'RetroArch', 'RA', Color(0xFF7A2FF2), Color(0xFFE23FA0)),
  _App('moonlight', 'Moonlight', 'PC', Color(0xFF1E6FFF), Color(0xFF16C4C4)),
  _App('kodi', 'Kodi', 'TV', Color(0xFF0B2E6B), Color(0xFF17B6E8)),
  _App('firefox', 'Firefox', null, Color(0xFFFF7A18), Color(0xFFE5202E)),
];
const List<_App> _catalogApps = [
  _App('local-app', 'Local App', 'LOCAL', Color(0xFF7040C8), Color(0xFFC33D83)),
  _App(
    'remote-app',
    'Remote App',
    'STREAM',
    Color(0xFF1565C0),
    Color(0xFF00A896),
  ),
];

const List<_App> _games = [
  _App('dolphin', 'Dolphin', 'GC', Color(0xFF0E7C7B), Color(0xFF3CC08A)),
  _App('ppsspp', 'PPSSPP', 'PSP', Color(0xFF3B2FBF), Color(0xFF2F7BE0)),
  _App('mgba', 'mGBA', 'GBA', Color(0xFF1B7A2F), Color(0xFF9BD100)),
];

MenuEntry _entry(_App a) => MenuEntry(
  id: a.id,
  title: a.title,
  exec: a.id,
  badge: a.badge,
  icon: '$_artDir/${a.id}.png', // absolute → assetsRoot is ignored
);

LauncherConfig _sampleConfig() {
  // Keep captures deterministic: the live clock belongs to the target UI, not
  // to visual regression fixtures.
  const settings = Settings(
    userName: 'Thomas',
    showClock: false,
    accent: Color(0xFF00E5FF),
  );
  return LauncherConfig(
    settings: settings,
    sections: [
      MenuSection(name: 'Media', entries: _media.map(_entry).toList()),
      MenuSection(name: 'Games', entries: _games.map(_entry).toList()),
    ],
  );
}

/// Paints a 512×512 diagonal-gradient cover with a big initial + the app name,
/// and writes it as a PNG. Uses dart:ui directly (works in the test renderer).
Future<void> _makeArt(_App app) async {
  const size = 512.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, size, size));

  // Diagonal gradient background.
  final bg = Paint()
    ..shader = ui.Gradient.linear(Offset.zero, const Offset(size, size), [
      app.a,
      app.b,
    ]);
  canvas.drawRect(const Rect.fromLTWH(0, 0, size, size), bg);

  // Soft darkening at the bottom for legibility.
  canvas.drawRect(
    const Rect.fromLTWH(0, size * 0.6, size, size * 0.4),
    Paint()
      ..shader = ui.Gradient.linear(
        const Offset(0, size * 0.6),
        const Offset(0, size),
        [const Color(0x00000000), const Color(0x66000000)],
      ),
  );

  void text(String s, double fontSize, double dy, FontWeight w) {
    final pb =
        ui.ParagraphBuilder(
            ui.ParagraphStyle(
              textAlign: TextAlign.center,
              fontFamily: 'Roboto',
              fontSize: fontSize,
              fontWeight: w,
            ),
          )
          ..pushStyle(ui.TextStyle(color: const Color(0xFFFFFFFF)))
          ..addText(s);
    final p = pb.build()..layout(const ui.ParagraphConstraints(width: size));
    canvas.drawParagraph(p, Offset(0, dy));
  }

  // Big initial as a faux logo, plus the app name near the bottom.
  text(
    app.title.substring(0, 1).toUpperCase(),
    240,
    size * 0.16,
    FontWeight.w800,
  );
  text(app.title, 44, size * 0.80, FontWeight.w600);

  final picture = recorder.endRecording();
  final image = await picture.toImage(size.toInt(), size.toInt());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File('$_artDir/${app.id}.png');
  await file.parent.create(recursive: true);
  await file.writeAsBytes(data!.buffer.asUint8List());
}

CatalogApplicationSection _agnosticSection() {
  const profile = MoonlightProfile(
    id: '1080p60',
    label: '1080p · 60 FPS',
    width: 1920,
    height: 1080,
    fps: 60,
    bitrateKbps: 20000,
  );
  final remoteCommand = MoonlightCommand.stream(
    host: '192.168.1.20',
    application: 'Remote App',
    profile: profile,
  );
  return CatalogApplicationSection(
    name: 'Mixed catalog',
    entries: [
      CatalogApplicationAdapter(
        namespace: 'local',
        sourceId: 'local-app',
        source: const CatalogSource(kind: CatalogSourceKind.local),
        title: 'Local App',
        subtitle: 'Installed locally',
        badge: 'LOCAL',
        artwork: Uri.file('$_artDir/local-app.png'),
        launchSpec: const ApplicationLaunchSpec(
          executable: '/usr/bin/local-app',
          arguments: ['--fullscreen'],
        ),
      ),
      CatalogApplicationAdapter(
        namespace: 'moonlight',
        sourceId: 'gaming-pc:42',
        source: const CatalogSource(
          kind: CatalogSourceKind.moonlight,
          groupId: 'gaming-pc',
        ),
        title: 'Remote App',
        subtitle: 'Gaming PC',
        badge: 'STREAM',
        artwork: Uri.file('$_artDir/remote-app.png'),
        launchSpec: ApplicationLaunchSpec(
          executable: 'moonlight',
          arguments: remoteCommand.processArguments,
          profile: AppProfile.realtime,
          guideAction: GuideAction.close,
        ),
      ),
    ],
  );
}

Future<void> _generateArt() async {
  for (final a in [..._media, ..._games, ..._catalogApps]) {
    await _makeArt(a);
  }
}

Future<void> _loadFontIfPresent(String family, List<String> candidates) async {
  for (final path in candidates) {
    final f = File(path);
    if (f.existsSync()) {
      final bytes = f.readAsBytesSync().buffer.asByteData();
      await (FontLoader(family)..addFont(Future.value(bytes))).load();
      return;
    }
  }
}

Future<void> _loadFonts() async {
  final home = Platform.environment['HOME'] ?? '/home/thomas';
  // package:flutter resolves inside the active SDK, on Windows and Linux.
  final packageConfig =
      jsonDecode(await File('.dart_tool/package_config.json').readAsString())
          as Map<String, dynamic>;
  final packages = packageConfig['packages'] as List<dynamic>;
  final flutter = packages.cast<Map<String, dynamic>>().firstWhere(
    (p) => p['name'] == 'flutter',
  );
  final root = File('.dart_tool/package_config.json').absolute.uri
      .resolve((flutter['rootUri'] as String).replaceFirst(RegExp(r'/?$'), '/'))
      .resolve('../../')
      .toFilePath();
  final materialFonts = '$root/bin/cache/artifacts/material_fonts';
  // The bundled UI font, every weight, as the kiosk renders it.
  final nunito = FontLoader(LauncherTheme.fontFamily);
  for (final file in Directory('assets/fonts').listSync().whereType<File>()) {
    if (!file.path.endsWith('.ttf')) continue;
    nunito.addFont(Future.value(file.readAsBytesSync().buffer.asByteData()));
  }
  await nunito.load();
  // Roboto draws the generated artwork; every weight, so medium/bold text is
  // not synthesised.
  final roboto = [
    for (final weight in ['Light', 'Regular', 'Medium', 'Bold', 'Black'])
      File('$materialFonts/Roboto-$weight.ttf'),
  ].where((file) => file.existsSync()).toList();
  if (roboto.isNotEmpty) {
    final loader = FontLoader('Roboto');
    for (final file in roboto) {
      loader.addFont(Future.value(file.readAsBytesSync().buffer.asByteData()));
    }
    await loader.load();
  } else {
    // Real text font (falls back to DejaVu if the SDK copy is absent).
    await _loadFontIfPresent('Roboto', [
      '$root/engine/src/flutter/txt/third_party/fonts/Roboto-Regular.ttf',
      '$home/flutter/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf',
      '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    ]);
  }
  // Complete icon font from the SDK (a release bundle copy is tree-shaken).
  await _loadFontIfPresent('MaterialIcons', [
    '$materialFonts/MaterialIcons-Regular.otf',
    'build/linux/x64/release/bundle/data/flutter_assets/fonts/MaterialIcons-Regular.otf',
    'build/flutter_assets/fonts/MaterialIcons-Regular.otf',
  ]);
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    // Keep checked-in artwork stable; only generate missing fixtures.
    if (!await File('$_artDir/moonlight.png').exists() ||
        !await File('$_artDir/remote-app.png').exists()) {
      await _generateArt();
    }
  });

  final config = _sampleConfig();
  final theme = LauncherTheme(accent: config.settings.accent);

  Future<void> capture(
    WidgetTester tester,
    String name,
    double w,
    double h,
    Widget child, {

    /// Extra time after the first frame, for a capture that waits on an
    /// animation the first frame only starts (the launch scrim's fade in).
    Duration settle = Duration.zero,
  }) async {
    tester.view
      ..devicePixelRatio = 1.0
      ..physicalSize = Size(w, h);
    addTearDown(tester.view.reset);

    // File-backed tile art loads asynchronously; precache it (inside runAsync,
    // since real I/O is involved) so it is painted at capture time. This MUST
    // happen against a bare tree, BEFORE the real widget tree is pumped:
    // precaching a FileImage while an Image.file widget for the same file is
    // already mounted deadlocks the test binding (Flutter ≥ 3.47) in a native
    // image-resolution path that not even a per-test `--timeout` can interrupt.
    // Warming the global ImageCache first means Image.file then paints straight
    // from the cache, so the art still shows up in the golden.
    await tester.pumpWidget(const MaterialApp(home: SizedBox.expand()));
    await tester.runAsync(() async {
      final ctx = tester.element(find.byType(SizedBox).first);
      final artworks = <String>[
        ...config.allEntries.map((entry) => entry.icon).whereType<String>(),
        ..._agnosticSection().entries
            .map((entry) => entry.artwork?.toFilePath())
            .whereType<String>(),
      ];
      for (final path in artworks) {
        final file = File(path);
        if (file.existsSync()) {
          final metrics = ResponsiveMetrics.of(
            Size(w, h),
            overscanFraction: config.settings.overscanSafeAreaFraction,
            tileAspectRatio: config.settings.tileAspectRatio,
            cornerRadiusFraction: config.settings.cornerRadiusFraction,
            uiScale: config.settings.uiScale,
          );
          // Both the row and the open-folder grid decode at their own width:
          // warm each cache entry, or the golden catches a half-loaded tile.
          // The Guide header shows the same cover as a small thumbnail.
          final overlayScale = theme.overlay.scaleFor(h);
          for (final width in {
            metrics.tileSize.round(),
            metrics.gridTileSize.round(),
            (theme.overlay.itemIconSize * 1.6 * overlayScale).round(),
          }) {
            await precacheImage(
              ResizeImage(FileImage(file), width: width),
              ctx,
            );
          }
        }
      }
    });

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme.material,
        home: Scaffold(backgroundColor: theme.background, body: child),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    // A provider resolved from a stream lands in a microtask: the rebuild it
    // asks for needs one more frame before the capture.
    await tester.pump();
    if (settle > Duration.zero) {
      await tester.pump(settle);
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
    // Dispose the StatusBar's periodic timer before the test ends.
    await tester.pumpWidget(const SizedBox());
  }

  Widget home() {
    return _homePreview(
      settings: config.settings,
      theme: theme,
      focus: FocusState(sections: config.sections, tileIndex: 1),
      assetsRoot: '/nonexistent', // force placeholder art
    );
  }

  Widget agnosticHome() {
    final section = _agnosticSection();
    return _homePreview(
      settings: config.settings,
      theme: theme,
      focus: FocusState(sections: [section], tileIndex: 1),
      assetsRoot: '/nonexistent',
    );
  }

  /// The launcher frozen on the starting application: a scrim names it until
  /// its window is correlated.
  Widget launchingHome() => _homePreview(
    settings: config.settings,
    theme: theme,
    focus: FocusState(sections: config.sections, tileIndex: 0),
    assetsRoot: '/nonexistent',
    launching: 'RetroArch',
  );

  FocusState folderFocus({required bool opened}) {
    // Seven local apps so an open folder really is a grid: two rows of tiles.
    final localApps = [..._media, ..._games].map(
      (app) => CatalogApplicationAdapter(
        namespace: 'local',
        sourceId: app.id,
        source: const CatalogSource(kind: CatalogSourceKind.local),
        title: app.title,
        badge: app.badge,
        artwork: Uri.file('$_artDir/${app.id}.png'),
        launchSpec: ApplicationLaunchSpec(executable: app.id),
      ),
    );
    final remote = _agnosticSection().entries.last;
    final applications = <CatalogApplication>[...localApps, remote];
    final nodes = const CatalogOrganizer({
      'local',
      'moonlight',
    }).organize(applications);
    final section = CatalogNodeSection(name: 'Accueil', entries: nodes);
    return FocusState(
      sections: [section],
      folderPath: opened ? const ['folder:local'] : const [],
      tileIndex: 0,
      tilesPerRow: ResponsiveMetrics.of(const Size(1920, 1080)).gridColumns,
    );
  }

  /// The home with a launch history: the empty band under the row names the
  /// last application and how long ago it was launched.
  Widget lastLaunchHome() => _homePreview(
    settings: config.settings,
    theme: theme,
    focus: FocusState(sections: config.sections, tileIndex: 1),
    assetsRoot: '/nonexistent',
    history: [
      LaunchRecord(
        'retroarch',
        title: 'RetroArch',
        at: _kNow.subtract(const Duration(hours: 2)),
      ),
      LaunchRecord(
        'kodi',
        title: 'Kodi',
        at: _kNow.subtract(const Duration(days: 2)),
      ),
    ],
  );

  /// A row cut at [Settings.defaultHomeRowLimit] ends on the "All software" tile, drawn with
  /// its own glyph rather than a preview of the artworks already on screen.
  Widget homeAllSoftware({bool opened = false}) {
    final apps = [
      for (var i = 0; i < Settings.defaultHomeRowLimit + 2; i++)
        CatalogApplicationAdapter(
          namespace: 'local',
          sourceId: '$i',
          source: const CatalogSource(kind: CatalogSourceKind.local),
          title: [..._media, ..._games][i % 7].title,
          artwork: Uri.file('$_artDir/${[..._media, ..._games][i % 7].id}.png'),
          launchSpec: ApplicationLaunchSpec(executable: '$i'),
        ),
    ];
    // Opened, the grid shows the whole catalogue sorted by title, the order
    // being named in the footer (R).
    final all = AllSoftwareFolder(
      title: const AppStrings('fr').text('All software'),
      children: opened
          ? bySoftwareSort(apps, const [], SoftwareSort.title)
          : apps,
      sort: opened ? SoftwareSort.title : SoftwareSort.recent,
    );
    return _homePreview(
      settings: config.settings,
      theme: theme,
      focus: FocusState(
        sections: [
          CatalogNodeSection(
            name: 'Apps',
            entries: withAllSoftware(apps, all, Settings.defaultHomeRowLimit),
          ),
        ],
        folderPath: [if (opened) all.id],
        tileIndex: opened ? 0 : Settings.defaultHomeRowLimit,
        tilesPerRow: ResponsiveMetrics.of(const Size(1920, 1080)).gridColumns,
      ),
      assetsRoot: '/nonexistent',
    );
  }

  Widget foldersHome({required bool opened}) => _homePreview(
    settings: config.settings.copyWith(
      folderSources: const {'local', 'moonlight'},
    ),
    theme: theme,
    focus: folderFocus(opened: opened),
    assetsRoot: '/nonexistent',
  );

  Widget homeDockFocused() {
    return _homePreview(
      settings: config.settings,
      theme: theme,
      focus: FocusState(
        sections: config.sections,
        region: FocusRegion.dock,
        dockIndex: 1,
      ),
      assetsRoot: '/nonexistent',
    );
  }

  /// The favourites row (Y) sits above the configured sections and its tiles
  /// wear the star, including where they also appear in their own section.
  Widget homeFavorites() {
    final pinned = config.sections.first.entries.take(2).toList();
    return _homePreview(
      settings: config.settings.copyWith(
        favoriteEntries: [for (final entry in pinned) entry.id],
      ),
      theme: theme,
      focus: FocusState(
        sections: [
          CatalogApplicationSection(name: 'Favorites', entries: pinned),
          ...config.sections,
        ],
        tileIndex: 1,
      ),
      assetsRoot: '/nonexistent',
    );
  }

  Widget overlay({
    required OverlaySessionKind sessionKind,
    required String title,
    Uri? artwork,
    DateTime? pausedSince,
  }) {
    return Stack(
      children: [
        _homePreview(
          settings: config.settings,
          theme: theme,
          focus: FocusState(sections: config.sections, tileIndex: 1),
          assetsRoot: '/nonexistent',
        ),
        Positioned.fill(
          child: _OverlayHost(
            sessionKind: sessionKind,
            title: title,
            artwork: artwork,
            pausedSince: pausedSince,
          ),
        ),
      ],
    );
  }

  Widget powerMenu() {
    return Stack(
      children: [
        _homePreview(
          settings: config.settings,
          theme: theme,
          focus: FocusState(
            sections: config.sections,
            region: FocusRegion.dock,
            dockIndex: 2,
          ),
          assetsRoot: '/nonexistent',
        ),
        const Positioned.fill(child: _PowerHost()),
      ],
    );
  }

  /// The confirmation the Power menu opens before stopping the machine.
  Widget powerConfirm() {
    return Stack(
      children: [
        _homePreview(
          settings: config.settings,
          theme: theme,
          focus: FocusState(
            sections: config.sections,
            region: FocusRegion.dock,
            dockIndex: 2,
          ),
          assetsRoot: '/nonexistent',
        ),
        const Positioned.fill(child: _PowerConfirmHost()),
      ],
    );
  }

  Widget tileOptions({bool details = false}) {
    return Stack(
      children: [
        _homePreview(
          settings: config.settings,
          theme: theme,
          focus: FocusState(sections: config.sections, tileIndex: 0),
          assetsRoot: '/nonexistent',
        ),
        Positioned.fill(child: _OptionsHost(details: details)),
      ],
    );
  }

  /// The session kept at the launcher leads the row under the cursor. With a
  /// [prompt], the cursor sits on the prompt's target, as after A on it.
  Widget retainedHome(
    CatalogApplication session, {
    SessionSwitchState? prompt,
  }) => _homePreview(
    settings: config.settings,
    theme: theme,
    focus: FocusState(
      sections: config.sections,
      session: session,
      tileIndex: prompt == null ? 0 : 1,
    ),
    assetsRoot: '/nonexistent',
    session: session,
    prompt: prompt,
  );

  /// Status bar with every item: two controllers (one low, one charging), the
  /// date before the clock, and a wired link.
  Widget homeStatusBar() => _homePreview(
    settings: config.settings.copyWith(
      showClock: true,
      showDate: true,
      language: 'fr',
    ),
    theme: theme,
    focus: FocusState(sections: config.sections, tileIndex: 1),
    assetsRoot: '/nonexistent',
    network: const NetworkWired(),
    batteries: const [
      ControllerBattery(
        name: 'Xbox Wireless Controller',
        percent: 80,
        inputNode: 'event12',
      ),
      ControllerBattery(
        name: '8BitDo Pro 2',
        percent: 12,
        charging: true,
        inputNode: 'event18',
      ),
      ControllerBattery(
        name: 'DualSense',
        level: BatteryLevel.critical,
        inputNode: 'event24',
      ),
    ],
    gamepads: const [
      InputDeviceInfo(
        eventPath: '/dev/input/event12',
        name: 'Xbox Wireless Controller',
        isGamepad: true,
      ),
      InputDeviceInfo(
        eventPath: '/dev/input/event18',
        name: '8BitDo Pro 2',
        isGamepad: true,
      ),
      InputDeviceInfo(
        eventPath: '/dev/input/event24',
        name: 'DualSense',
        isGamepad: true,
      ),
    ],
  );

  /// Pages previewed without their route container get the ambient values
  /// the container would provide.
  Widget scoped(Widget child, {double uiScale = 1}) => LauncherScope(
    theme: theme,
    strings: const AppStrings('en'),
    assetsRoot: '',
    uiScale: uiScale,
    child: child,
  );

  Widget controllers(
    List<InputDeviceInfo> devices, {
    Map<String, ControllerBattery> batteries = const {},
  }) => scoped(ControllersPage(devices: devices, batteries: batteries));

  Widget controllerTesting() {
    const device = InputDeviceInfo(
      eventPath: '/dev/input/event12',
      name: 'Xbox Wireless Controller',
      isGamepad: true,
    );
    return scoped(
      ControllersPage(
        devices: const [device],
        selectedIndex: 0,
        testingDevicePath: device.eventPath,
        inputStates: const {
          '/dev/input/event12': ControllerInputSnapshot(
            buttons: {GamepadCode.btnSouth, GamepadCode.btnTl},
            axes: {0: 18000, 1: -8000, 3: -12000, 4: 6000},
            guideDetected: true,
          ),
        },
        onCloseTest: () {},
      ),
    );
  }

  Widget settings({
    bool onContent = false,
    bool learning = false,
    int categoryIndex = 0,
    int rowIndex = 0,
    String? pairingPin,
    int? editValue,
    GameFoldersPanel? gameFolders,
    double uiScale = 1,
    SystemInfo system = const SystemInfo(),
    String? address,
    Size screenSize = const Size(1920, 1080),
  }) {
    return scoped(
      uiScale: uiScale,
      SettingsPage(
        nav: SettingsNavState(
          categoryIndex: categoryIndex,
          rowIndex: rowIndex,
          onContent: onContent,
          learning: learning,
          pairingPin: pairingPin,
          editValue: editValue,
        ),
        view: SettingsView(
          guideBinding: Binding.guideButton(),
          gamepadCount: 1,
          moonlightHost: 'Gaming PC',
          moonlightProfile: '1080p · 60 FPS',
          moonlightApplication: 'Steam Big Picture',
          detectedGames: '12 games',
          system: system,
          address: address,
          screenSize: screenSize,
        ),
        settings: config.settings.copyWith(
          gameFolders: const ['/home/thomas/Games', '/media/thomas/USB/Jeux'],
          uiScale: uiScale,
        ),
        gameFolders: gameFolders,
      ),
    );
  }

  testWidgets(
    'home 1280x720',
    (t) => capture(t, 'home_1280x720', 1280, 720, home()),
  );
  testWidgets(
    'home 1920x1080',
    (t) => capture(t, 'home_1920x1080', 1920, 1080, home()),
  );
  testWidgets(
    'home launching 1920x1080',
    (t) => capture(
      t,
      'home_launching_1920x1080',
      1920,
      1080,
      launchingHome(),
      // The scrim fades in over `OverlayThemeTokens.animation`.
      settle: const Duration(milliseconds: 200),
    ),
  );
  testWidgets(
    'home ultrawide 3440x1440',
    (t) => capture(t, 'home_3440x1440', 3440, 1440, home()),
  );
  testWidgets('home agnostic local and Moonlight catalog 1920x1080', (t) async {
    final section = _agnosticSection();
    final local = section.entries[0];
    final remote = section.entries[1];
    expect(local.id, 'local:local-app');
    expect(local.launchSpec.executable, '/usr/bin/local-app');
    expect(remote.id, 'moonlight:gaming-pc:42');
    expect(remote.subtitle, 'Gaming PC');
    expect(remote.launchSpec.profile, AppProfile.realtime);
    expect(
      remote.launchSpec.arguments,
      containsAllInOrder([
        'stream',
        '-width',
        '1920',
        '-height',
        '1080',
        '-app',
        'Remote App',
        '192.168.1.20',
      ]),
    );
    await capture(
      t,
      'home_agnostic_catalog_1920x1080',
      1920,
      1080,
      agnosticHome(),
    );
  });
  testWidgets(
    'folders before opening 1920x1080',
    (t) => capture(
      t,
      'home_folders_before_click_1920x1080',
      1920,
      1080,
      foldersHome(opened: false),
    ),
  );
  testWidgets(
    'local folder after opening 1920x1080',
    (t) => capture(
      t,
      'home_folder_local_after_click_1920x1080',
      1920,
      1080,
      foldersHome(opened: true),
    ),
  );
  testWidgets(
    'toast error 1920x1080',
    (t) => capture(
      t,
      'toast_error_1920x1080',
      1920,
      1080,
      _toastPreview(
        settings: config.settings,
        theme: theme,
        toast: const Toast(
          'Could not save setting',
          severity: ToastSeverity.error,
        ),
        home: home(),
      ),
      settle: const Duration(milliseconds: 250),
    ),
  );
  testWidgets(
    'toast info 1920x1080',
    (t) => capture(
      t,
      'toast_info_1920x1080',
      1920,
      1080,
      _toastPreview(
        settings: config.settings,
        theme: theme,
        toast: const Toast('Added to favourites'),
        home: home(),
      ),
      settle: const Duration(milliseconds: 250),
    ),
  );
  testWidgets(
    'power confirm 1920x1080',
    (t) => capture(t, 'power_confirm_1920x1080', 1920, 1080, powerConfirm()),
  );
  testWidgets(
    'home dock focused 1920x1080',
    (t) => capture(t, 'home_dock_1920x1080', 1920, 1080, homeDockFocused()),
  );
  testWidgets(
    'home All software tile 1920x1080',
    (t) => capture(
      t,
      'home_all_software_1920x1080',
      1920,
      1080,
      homeAllSoftware(),
    ),
  );
  testWidgets(
    'home All software grid sorted by title 1920x1080',
    (t) => capture(
      t,
      'home_all_software_grid_1920x1080',
      1920,
      1080,
      homeAllSoftware(opened: true),
    ),
  );
  testWidgets(
    'home favourites 1920x1080',
    (t) => capture(t, 'home_favorites_1920x1080', 1920, 1080, homeFavorites()),
  );
  testWidgets(
    'home last launch 1920x1080',
    (t) =>
        capture(t, 'home_last_launch_1920x1080', 1920, 1080, lastLaunchHome()),
  );
  testWidgets(
    'overlay local paused 1920x1080',
    (t) => capture(
      t,
      'overlay_1920x1080',
      1920,
      1080,
      overlay(
        sessionKind: OverlaySessionKind.localPaused,
        title: 'RetroArch',
        artwork: Uri.file('$_artDir/retroarch.png'),
        pausedSince: _kNow.subtract(const Duration(minutes: 12)),
      ),
    ),
  );
  testWidgets(
    'overlay Moonlight active 1920x1080',
    (t) => capture(
      t,
      'overlay_moonlight_1920x1080',
      1920,
      1080,
      overlay(
        sessionKind: OverlaySessionKind.moonlightActive,
        title: 'Steam Big Picture',
      ),
    ),
  );
  testWidgets(
    'power menu 1920x1080',
    (t) => capture(t, 'power_menu_1920x1080', 1920, 1080, powerMenu()),
  );
  testWidgets(
    'tile options menu 1920x1080',
    (t) => capture(t, 'options_menu_1920x1080', 1920, 1080, tileOptions()),
  );
  testWidgets(
    'tile options details 1920x1080',
    (t) => capture(
      t,
      'options_details_1920x1080',
      1920,
      1080,
      tileOptions(details: true),
    ),
  );
  testWidgets(
    'home retained Moonlight session 1920x1080',
    (t) => capture(
      t,
      'home_retained_session_1920x1080',
      1920,
      1080,
      retainedHome(
        const CatalogApplicationAdapter(
          namespace: 'moonlight',
          sourceId: 'host:steam',
          source: CatalogSource(kind: CatalogSourceKind.moonlight),
          title: 'Steam Big Picture',
          subtitle: 'Gaming PC',
          badge: 'STREAM',
          launchSpec: ApplicationLaunchSpec(
            executable: 'moonlight',
            profile: AppProfile.realtime,
            guideAction: GuideAction.openMenu,
          ),
        ),
      ),
    ),
  );
  testWidgets(
    'home retained local session 1920x1080',
    (t) => capture(
      t,
      'home_retained_local_1920x1080',
      1920,
      1080,
      retainedHome(config.sections.first.entries[2]),
    ),
  );
  testWidgets(
    'close the retained session prompt 1920x1080',
    (t) => capture(
      t,
      'session_switch_1920x1080',
      1920,
      1080,
      retainedHome(
        config.sections.first.entries[2],
        prompt: SessionSwitchState(
          running: config.sections.first.entries[2],
          target: config.sections.first.entries[0],
        ),
      ),
    ),
  );
  testWidgets(
    'controllers empty 1920x1080',
    (t) => capture(
      t,
      'controllers_empty_1920x1080',
      1920,
      1080,
      controllers(const []),
    ),
  );
  testWidgets(
    'controllers one 1920x1080',
    (t) => capture(
      t,
      'controllers_one_1920x1080',
      1920,
      1080,
      controllers(const [
        InputDeviceInfo(
          eventPath: '/dev/input/event12',
          name: 'Xbox Wireless Controller',
          isGamepad: true,
        ),
      ]),
    ),
  );
  testWidgets(
    'controllers multiple 1920x1080',
    (t) => capture(
      t,
      'controllers_multiple_1920x1080',
      1920,
      1080,
      controllers(
        const [
          InputDeviceInfo(
            eventPath: '/dev/input/event12',
            name: 'Xbox Wireless Controller',
            isGamepad: true,
          ),
          InputDeviceInfo(
            eventPath: '/dev/input/event18',
            name: '8BitDo Pro 2',
            isGamepad: true,
          ),
        ],
        batteries: const {
          '/dev/input/event12': ControllerBattery(
            name: 'Xbox Wireless Controller',
            percent: 80,
          ),
          '/dev/input/event18': ControllerBattery(
            name: '8BitDo Pro 2',
            percent: 22,
            charging: true,
          ),
        },
      ),
    ),
  );
  testWidgets(
    'controllers interactive test 1920x1080',
    (t) => capture(
      t,
      'controllers_testing_1920x1080',
      1920,
      1080,
      controllerTesting(),
    ),
  );
  testWidgets(
    'profile settings 1920x1080',
    (t) => capture(
      t,
      'settings_profile_1920x1080',
      1920,
      1080,
      settings(rowIndex: 1, onContent: true),
    ),
  );
  testWidgets(
    'profile picture picker 1920x1080',
    (t) => capture(
      t,
      'settings_profile_picture_1920x1080',
      1920,
      1080,
      settings(
        rowIndex: 2,
        onContent: true,
        gameFolders: GameFolderBrowser(
          roots: const ['/home/thomas'],
          path: '/home/thomas/Photos',
          folders: const ['/home/thomas/Photos/Vacances'],
          images: const [
            '/home/thomas/Photos/me.png',
            '/home/thomas/Photos/avatar.jpg',
          ],
          picker: FolderPicker.avatar,
          selected: 1,
        ),
      ),
    ),
  );
  testWidgets(
    'settings 1920x1080',
    (t) => capture(
      t,
      'settings_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 1),
    ),
  );
  testWidgets(
    'settings content focused 1920x1080',
    (t) => capture(
      t,
      'settings_content_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 1, onContent: true),
    ),
  );
  testWidgets(
    'settings learning 1920x1080',
    (t) => capture(
      t,
      'settings_learning_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 1, onContent: true, learning: true),
    ),
  );
  testWidgets(
    'Appearance settings, tile order selected 1920x1080',
    (t) => capture(
      t,
      'settings_appearance_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 2, rowIndex: 8, onContent: true),
    ),
  );
  for (final (name, battery) in [
    (
      'charging',
      const BatteryStatus(percent: 64, charge: BatteryCharge.charging),
    ),
    ('low', const BatteryStatus(percent: 11)),
  ])
    testWidgets(
      'status bar battery $name 2560x1600',
      (t) => capture(
        t,
        'status_battery_${name}_2560x1600',
        2560,
        1600,
        _homePreview(
          settings: config.settings.copyWith(showClock: true),
          theme: theme,
          focus: FocusState(sections: config.sections, tileIndex: 1),
          assetsRoot: '/nonexistent',
          battery: battery,
        ),
      ),
    );
  testWidgets(
    'home status bar 1920x1080',
    (t) => capture(t, 'home_status_bar_1920x1080', 1920, 1080, homeStatusBar()),
  );
  testWidgets(
    'Appearance settings, status bar clock selected 1920x1080',
    (t) => capture(
      t,
      'settings_status_bar_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 2, rowIndex: 11, onContent: true),
    ),
  );
  testWidgets(
    'Tiles per row being set 1920x1080',
    (t) => capture(
      t,
      'settings_row_limit_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 2, rowIndex: 9, onContent: true, editValue: 24),
    ),
  );
  testWidgets(
    'Interface size being set 1920x1080',
    (t) => capture(
      t,
      'settings_ui_scale_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 2, rowIndex: 2, onContent: true, editValue: 125),
    ),
  );
  testWidgets(
    'home at 150 % on a small screen 1280x720',
    (t) => capture(
      t,
      'home_ui_scale_150_1280x720',
      1280,
      720,
      _homePreview(
        settings: config.settings.copyWith(uiScale: 1.5, showDate: true),
        theme: theme,
        focus: FocusState(sections: config.sections, tileIndex: 1),
        assetsRoot: '/nonexistent',
      ),
    ),
  );
  testWidgets(
    'Appearance settings at 150 % on a small screen 1280x720',
    (t) => capture(
      t,
      'settings_ui_scale_150_1280x720',
      1280,
      720,
      settings(categoryIndex: 2, rowIndex: 2, onContent: true, uiScale: 1.5),
    ),
  );
  testWidgets(
    'Appearance settings, accent colour selected 1920x1080',
    (t) => capture(
      t,
      'settings_appearance_accent_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 2, rowIndex: 1, onContent: true),
    ),
  );
  testWidgets(
    'Appearance settings, volume selected 1920x1080',
    (t) => capture(
      t,
      'settings_appearance_volume_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 2, rowIndex: 4, onContent: true),
    ),
  );
  testWidgets(
    'Moonlight settings 1920x1080',
    (t) => capture(
      t,
      'settings_moonlight_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 3, rowIndex: 2, onContent: true),
    ),
  );
  testWidgets(
    'Moonlight pairing 1920x1080',
    (t) => capture(
      t,
      'settings_moonlight_pairing_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: 3,
        rowIndex: 2,
        onContent: true,
        pairingPin: '0427',
      ),
    ),
  );
  testWidgets(
    'About settings 1920x1080',
    (t) => capture(
      t,
      'settings_about_1920x1080',
      1920,
      1080,
      // Read-only category: the controller does not enter its rows.
      settings(
        categoryIndex: 5,
        system: const SystemInfo(
          machine: 'switch-kiosk',
          operatingSystem: 'Debian GNU/Linux 12 (bookworm)',
          kernel: '6.1.0-13-amd64',
          uptime: Duration(days: 3, hours: 4, minutes: 12),
          diskFreeBytes: 312000000000,
          diskTotalBytes: 503000000000,
        ),
        address: '192.168.1.42',
      ),
    ),
  );
  testWidgets(
    'Games settings 1920x1080',
    (t) => capture(
      t,
      'settings_games_1920x1080',
      1920,
      1080,
      settings(categoryIndex: 4, onContent: true),
    ),
  );
  testWidgets(
    'Game folders list 1920x1080',
    (t) => capture(
      t,
      'settings_game_folders_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: 4,
        onContent: true,
        gameFolders: const GameFoldersList(1),
      ),
    ),
  );
  testWidgets(
    'Game folder browser 1920x1080',
    (t) => capture(
      t,
      'settings_game_folder_browser_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: 4,
        onContent: true,
        gameFolders: GameFolderBrowser(
          roots: const ['/home/thomas', '/'],
          path: '/home/thomas/Games',
          folders: const [
            '/home/thomas/Games/Celeste',
            '/home/thomas/Games/Hades',
            '/home/thomas/Games/Hollow Knight',
          ],
          selected: 2,
        ),
      ),
    ),
  );
}

class _OverlayHost extends StatelessWidget {
  const _OverlayHost({
    required this.sessionKind,
    required this.title,
    this.artwork,
    this.pausedSince,
  });

  final OverlaySessionKind sessionKind;
  final String title;
  final Uri? artwork;
  final DateTime? pausedSince;
  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(
          LauncherTheme(accent: const Color(0xFF00E5FF)),
        ),
        overlayProvider.overrideWith(_PreviewOverlay.new),
        clockProvider.overrideWithValue(() => _kNow),
      ],
      child: LauncherScopeHost(
        child: OverlayMenu(
          appTitle: title,
          sessionKind: sessionKind,
          artwork: artwork,
          pausedSince: pausedSince,
        ),
      ),
    );
  }
}

Widget _homePreview({
  required Settings settings,
  required LauncherTheme theme,
  required FocusState focus,
  required String assetsRoot,
  CatalogApplication? session,
  SessionSwitchState? prompt,
  NetworkStatus network = const NetworkWireless(signal: 1),
  BatteryStatus? battery,
  List<ControllerBattery> batteries = const [],
  List<InputDeviceInfo> gamepads = const [],
  String? launching,
  List<LaunchRecord> history = const [],
}) => ProviderScope(
  overrides: [
    launchHistoryStoreProvider.overrideWithValue(
      MemoryLaunchHistoryStore.records(history),
    ),
    networkPortProvider.overrideWithValue(_FixedNetwork(network)),
    batteryPortProvider.overrideWithValue(_FixedBattery(battery)),
    controllerBatteryPortProvider.overrideWithValue(_FixedBatteries(batteries)),
    connectedGamepadsProvider.overrideWithValue(gamepads),
    clockProvider.overrideWithValue(() => _kNow),
    settingsProvider.overrideWithValue(settings),
    themeProvider.overrideWithValue(theme),
    sectionsProvider.overrideWithValue(focus.sections),
    focusProvider.overrideWith(() => _PreviewFocus(focus)),
    assetsRootProvider.overrideWithValue(assetsRoot),
    lifecycleSnapshotProvider.overrideWith(
      (ref) => Stream.value(
        launching == null
            ? null
            : LifecycleSnapshot(
                state: LifecycleState.starting,
                applicationId: 'launching',
                title: launching,
              ),
      ),
    ),
    retainedSessionProvider.overrideWithValue(session),
    sessionSwitchProvider.overrideWithValue(prompt),
  ],
  child: const HomeContainer(),
);

/// A toast frozen over the home, as the shell draws it.
Widget _toastPreview({
  required Settings settings,
  required LauncherTheme theme,
  required Toast toast,
  required Widget home,
}) => ProviderScope(
  overrides: [
    settingsProvider.overrideWithValue(settings),
    themeProvider.overrideWithValue(theme),
    toastProvider.overrideWith(() => _FixedToast(toast)),
  ],
  child: Stack(
    children: [
      home,
      const Positioned(left: 0, right: 0, bottom: 0, child: ToastLayer()),
    ],
  ),
);

class _FixedToast extends ToastNotifier {
  _FixedToast(this.toast);
  final Toast toast;
  @override
  Toast? build() => toast;
}

class _FixedNetwork implements NetworkPort {
  const _FixedNetwork(this.value);
  final NetworkStatus value;
  @override
  Stream<NetworkStatus> watch() => Stream.value(value);
}

class _FixedBattery implements BatteryPort {
  const _FixedBattery(this.value);
  final BatteryStatus? value;
  @override
  Stream<BatteryStatus?> watch() => Stream.value(value);
}

class _FixedBatteries implements ControllerBatteryPort {
  const _FixedBatteries(this.value);
  final List<ControllerBattery> value;
  @override
  Stream<List<ControllerBattery>> watch() => Stream.value(value);
}

class _PreviewFocus extends FocusNotifier {
  _PreviewFocus(this.initial);
  final FocusState initial;
  @override
  FocusState build() => initial;
}

class _PreviewOverlay extends OverlayNotifier {
  @override
  OverlayChoice? build() => OverlayChoice.resume;
}

class _PowerHost extends StatelessWidget {
  const _PowerHost();

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(
          LauncherTheme(accent: const Color(0xFF00E5FF)),
        ),
        powerMenuProvider.overrideWithValue(PowerAction.sleep),
      ],
      child: const LauncherScopeHost(child: PowerMenu()),
    );
  }
}

class _PowerConfirmHost extends StatelessWidget {
  const _PowerConfirmHost();

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(
          LauncherTheme(accent: const Color(0xFF00E5FF)),
        ),
        powerConfirmProvider.overrideWithValue(
          const PowerConfirmState(
            PowerAction.powerOff,
            selected: PowerConfirmChoice.confirm,
          ),
        ),
      ],
      child: const LauncherScopeHost(child: PowerConfirmDialog()),
    );
  }
}

class _OptionsHost extends StatelessWidget {
  const _OptionsHost({required this.details});

  final bool details;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(
          LauncherTheme(accent: const Color(0xFF00E5FF)),
        ),
        optionsMenuProvider.overrideWithValue(
          OptionsMenuState(
            node: const CatalogApplicationAdapter(
              namespace: 'local',
              sourceId: 'retroarch',
              source: CatalogSource(kind: CatalogSourceKind.local),
              title: 'RetroArch',
              launchSpec: ApplicationLaunchSpec(
                executable: 'retroarch',
                arguments: ['-f'],
              ),
            ),
            canClose: true,
            detailsVisible: details,
          ),
        ),
      ],
      child: const LauncherScopeHost(child: OptionsMenu()),
    );
  }
}
