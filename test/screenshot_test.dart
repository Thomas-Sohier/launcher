// Headless UI capture ("front" preview) — renders the real widget tree and
// writes PNG goldens. Run with:
//   flutter test --update-goldens test/screenshot_test.dart
// The PNGs land in test/goldens/. References are updated only with --update-goldens.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/app/level_osd_layer.dart';
import 'package:switch_launcher/src/app/routes/route_containers.dart';
import 'package:switch_launcher/src/app/toast_layer.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/connection_link.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/battery/models/charge_limit.dart';
import 'package:switch_launcher/src/features/battery/presentation/system_status_strip.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/catalog/application/app_source_port.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_organizer.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/catalog/models/library_filter.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/help/help_bubble.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/launch_notice.dart';
import 'package:switch_launcher/src/features/monitor/models/system_telemetry.dart';
import 'package:switch_launcher/src/features/network/application/network_port.dart';
import 'package:switch_launcher/src/features/network/application/wireguard_config.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/network/models/wifi_details.dart';
import 'package:switch_launcher/src/features/network/models/wifi_state.dart';
import 'package:switch_launcher/src/features/network/models/wireguard_state.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/features/options/presentation/options_menu.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/close_game_state.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/overlay/presentation/close_game_dialog.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/features/overlay/presentation/switch_game_dialog.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/presentation/power_confirm_dialog.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/game_usage_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/models/perf_presentation.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_menu.dart';
import 'package:switch_launcher/src/features/session_switch/application/session_switch_provider.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/features/session_switch/models/switch_game_state.dart';
import 'package:switch_launcher/src/features/settings/application/phone_import_provider.dart';
import 'package:switch_launcher/src/features/settings/models/phone_import_state.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/models/wifi_band_state.dart';
import 'package:switch_launcher/src/features/settings/presentation/game_config_view.dart';
import 'package:switch_launcher/src/features/settings/presentation/phone_import_dialogs.dart';
import 'package:switch_launcher/src/features/settings/presentation/remove_confirm_dialog.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/wifi_band_dialog.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/features/text_entry/presentation/text_entry_layer.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/features/update/models/release_notes_state.dart';
import 'package:switch_launcher/src/features/update/presentation/release_notes_dialog.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/level_osd_provider.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/system_monitor_providers.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

import 'support/wireguard_samples.dart';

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
  _App('steam', 'Steam', 'PC', Color(0xFF1E6FFF), Color(0xFF16C4C4)),
  _App('kodi', 'Kodi', 'TV', Color(0xFF0B2E6B), Color(0xFF17B6E8)),
  _App('firefox', 'Firefox', null, Color(0xFFFF7A18), Color(0xFFE5202E)),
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
    user: UserSettings(name: 'Thomas'),
    statusBar: StatusBarSettings(showClock: false),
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

Future<void> _generateArt() async {
  for (final a in [..._media, ..._games]) {
    await _makeArt(a);
  }
}

/// Cover-like pictures for the launch screen: a dusk landscape, 16:9 or
/// portrait, so the captures show a decoded artwork rather than a placeholder.
final String _sceneDir = '${Directory.current.path}/test/fixtures/launch';
final String _landscapeArt = '$_sceneDir/landscape.png';
final String _portraitArt = '$_sceneDir/portrait.png';

Future<void> _makeScene(String path, int width, int height) async {
  final w = width.toDouble();
  final h = height.toDouble();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    Rect.fromLTWH(0, 0, w, h),
    Paint()
      ..shader = ui.Gradient.linear(
        Offset.zero,
        Offset(0, h),
        const [Color(0xFF1B1F5E), Color(0xFF8A3F8F), Color(0xFFFF9A52)],
        const [0, .5, .85],
      ),
  );
  canvas.drawCircle(
    Offset(w * .68, h * .5),
    w * .11,
    Paint()..color = const Color(0xFFFFE3A0),
  );
  void ridge(List<double> ys, Color color) {
    final path = Path()..moveTo(0, h);
    for (var i = 0; i < ys.length; i++) {
      path.lineTo(w * i / (ys.length - 1), h * ys[i]);
    }
    canvas.drawPath(path..lineTo(w, h), Paint()..color = color);
  }

  ridge([.72, .55, .68, .5, .66, .58, .74], const Color(0xFF5B2C6F));
  ridge([.8, .72, .62, .78, .7, .84, .68], const Color(0xFF2E1A47));
  ridge([.86, .9, .82, .92, .85, .94, .88], const Color(0xFF12102A));
  final builder =
      ui.ParagraphBuilder(
          ui.ParagraphStyle(
            textAlign: TextAlign.center,
            fontFamily: 'Roboto',
            fontSize: w * .11,
            fontWeight: FontWeight.w900,
          ),
        )
        ..pushStyle(
          ui.TextStyle(color: const Color(0xFFFFFFFF), letterSpacing: w * .02),
        )
        ..addText('AFTERGLOW');
  canvas.drawParagraph(
    builder.build()..layout(ui.ParagraphConstraints(width: w)),
    Offset(0, h * .1),
  );
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(data!.buffer.asUint8List());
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
    'build/flutter_assets/fonts/MaterialIcons-Regular.otf',
  ]);
}

void main() {
  setUpAll(() async {
    await _loadFonts();
    // Keep checked-in artwork stable; only generate missing fixtures.
    if (!await File('$_artDir/steam.png').exists()) {
      await _generateArt();
    }
    if (!await File(_landscapeArt).exists()) {
      await _makeScene(_landscapeArt, 1280, 720);
    }
    if (!await File(_portraitArt).exists()) {
      await _makeScene(_portraitArt, 600, 900);
    }
  });

  final config = _sampleConfig();
  final sections = [
    for (final section in config.sections)
      CatalogApplicationSection(
        name: section.name,
        entries: [
          for (final entry in section.entries) entry.toCatalogApplication(),
        ],
      ),
  ];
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

    /// Artwork of the launch screen and the interface size it is drawn at.
    String? launchArtwork,
    double uiScale = 1,

    /// Real blurred shadows instead of the test binding's solid ones.
    bool softShadows = false,

    /// Application whose profile was asked for with Y during the start.
    String? latched,
  }) async {
    if (softShadows) debugDisableShadows = false;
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
      if (launchArtwork != null) {
        await precacheImage(
          LaunchScreen.artworkProvider(
            fileImage(launchArtwork)!,
            theme.at(ModalStyle.unitFor(h, uiScale)).launch,
            1,
          ),
          ctx,
        );
      }
      final artworks = <String>[
        ...config.allEntries.map((entry) => entry.icon).whereType<String>(),
      ];
      for (final path in artworks) {
        final file = File(path);
        if (file.existsSync()) {
          final metrics = ResponsiveMetrics.of(
            Size(w, h),
            overscanFraction: config.settings.home.overscanSafeAreaFraction,
            tileAspectRatio: config.settings.home.tileAspectRatio,
            cornerRadiusFraction: config.settings.home.cornerRadiusFraction,
            uiScale: config.settings.uiScale,
            gridColumns: config.settings.home.gridColumns,
          );
          // Both the row and the open-folder grid decode at their own width:
          // warm each cache entry, or the golden catches a half-loaded tile.
          // The Guide header shows the same cover as a small thumbnail.
          final overlayStyle = theme.at(
            ModalStyle.unitFor(h, config.settings.uiScale),
          );
          final settingsStyle = theme
              .at(SettingsStyle.unitFor(h, uiScale))
              .settings;
          for (final width in {
            settingsStyle.thumbnailSize.round(),
            settingsStyle.headerCoverSize.round(),
            metrics.tileSize.round(),
            metrics.gridTileWidth.round(),
            overlayStyle.modal.coverSize.round(),
            overlayStyle.modal.coverRowSize.round(),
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
        home: Scaffold(backgroundColor: theme.colors.background, body: child),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    // A provider resolved from a stream lands in a microtask: the rebuild it
    // asks for needs one more frame before the capture.
    await tester.pump();
    if (latched != null) {
      ProviderScope.containerOf(
        tester.element(find.byType(LaunchNotice)),
      ).read(launchProfileLatchProvider.notifier).request(latched);
      await tester.pump();
    }
    if (settle > Duration.zero) {
      await tester.pump(settle);
    }
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
    debugDisableShadows = true;
    // Dispose the StatusBar's periodic timer before the test ends.
    await tester.pumpWidget(const SizedBox());
  }

  Widget home() {
    return _homePreview(
      settings: config.settings,
      theme: theme,
      focus: FocusState(sections: sections, tileIndex: 1),
      assetsRoot: '/nonexistent', // force placeholder art
    );
  }

  /// The launcher frozen on the starting application: a scrim names it until
  /// its window is correlated.
  Widget launchingHome() => _homePreview(
    settings: config.settings,
    theme: theme,
    focus: FocusState(sections: sections),
    assetsRoot: '/nonexistent',
    launching: 'RetroArch',
  );

  FocusState folderFocus({required bool opened}) {
    // Seven local apps so an open folder really is a grid: two rows of tiles.
    final localApps = [..._media, ..._games].map(
      (app) => CatalogApplicationAdapter(
        namespace: 'local',
        sourceId: app.id,
        source: const CatalogSource(kind: CatalogSourceKind.manual),
        title: app.title,
        badge: app.badge,
        artwork: Uri.file('$_artDir/${app.id}.png'),
        launchSpec: ApplicationLaunchSpec(executable: app.id),
      ),
    );
    final nodes = CatalogOrganizer({
      'local',
    }, (c) => c.label).organize(localApps.toList());
    final section = CatalogNodeSection(name: 'Accueil', entries: nodes);
    return FocusState(
      sections: [section],
      folderPath: opened ? const ['folder:mine'] : const [],
      tilesPerRow: ResponsiveMetrics.of(const Size(1920, 1080)).gridColumns,
    );
  }

  /// The home with a launch history: the empty band under the row names the
  /// last application and how long ago it was launched.
  Widget lastLaunchHome() => _homePreview(
    settings: config.settings,
    theme: theme,
    focus: FocusState(sections: sections, tileIndex: 1),
    assetsRoot: '/nonexistent',
    playTime: const {'retroarch': Duration(hours: 12, minutes: 40)},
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

  /// A row cut at [HomeSettings.defaultRowLimit] ends on the "All software" tile, drawn with
  /// its own glyph rather than a preview of the artworks already on screen.
  Widget homeAllSoftware({bool opened = false}) {
    final apps = [
      for (var i = 0; i < HomeSettings.defaultRowLimit + 2; i++)
        CatalogApplicationAdapter(
          namespace: 'local',
          sourceId: '$i',
          source: CatalogSource(
            kind: i.isEven ? CatalogSourceKind.steam : CatalogSourceKind.manual,
          ),
          title: [..._media, ..._games][i % 7].title,
          artwork: Uri.file('$_artDir/${[..._media, ..._games][i % 7].id}.png'),
          launchSpec: ApplicationLaunchSpec(executable: '$i'),
        ),
    ];
    // Opened, the grid shows the Steam filter, named in the footer with its
    // count (L/R).
    final all = AllSoftwareFolder(
      title: const AppStrings('fr').text('All software'),
      children: apps,
    );
    return _homePreview(
      settings: config.settings,
      theme: theme,
      focus: FocusState(
        sections: [
          CatalogNodeSection(
            name: 'Apps',
            entries: withAllSoftware(apps, all, HomeSettings.defaultRowLimit),
          ),
        ],
        folderPath: [if (opened) all.id],
        libraryFilter: opened ? LibraryFilter.steam : LibraryFilter.all,
        tileIndex: opened ? 0 : HomeSettings.defaultRowLimit,
        tilesPerRow: ResponsiveMetrics.of(const Size(1920, 1080)).gridColumns,
      ),
      assetsRoot: '/nonexistent',
    );
  }

  Widget foldersHome({required bool opened}) => _homePreview(
    settings: config.settings.copyWith(
      home: config.settings.home.copyWith(folderSources: const {'local'}),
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
        sections: sections,
        region: FocusRegion.dock,
        dockIndex: 1,
      ),
      assetsRoot: '/nonexistent',
    );
  }

  /// The favourites row (Y) sits above the configured sections and its tiles
  /// wear the star, including where they also appear in their own section.
  Widget homeFavorites() {
    final pinned = sections.first.entries.take(2).toList();
    return _homePreview(
      settings: config.settings.copyWith(
        home: config.settings.home.copyWith(
          favoriteEntries: [for (final entry in pinned) entry.id],
        ),
      ),
      theme: theme,
      focus: FocusState(
        sections: [
          CatalogApplicationSection(name: 'Favorites', entries: pinned),
          ...sections,
        ],
        tileIndex: 1,
      ),
      assetsRoot: '/nonexistent',
    );
  }

  Widget overlay({
    required String title,
    Uri? artwork,
    DateTime? pausedSince,
    LauncherModal? modal,
  }) {
    return Stack(
      children: [
        _homePreview(
          settings: config.settings,
          theme: theme,
          focus: FocusState(sections: sections, tileIndex: 1),
          assetsRoot: '/nonexistent',
        ),
        Positioned.fill(
          child: _OverlayHost(
            title: title,
            artwork: artwork,
            pausedSince: pausedSince,
            modal: modal,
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
            sections: sections,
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
            sections: sections,
            region: FocusRegion.dock,
            dockIndex: 2,
          ),
          assetsRoot: '/nonexistent',
        ),
        const Positioned.fill(child: _PowerConfirmHost()),
      ],
    );
  }

  /// The notes shown before an update is installed.
  Widget releaseNotes() {
    return Stack(
      children: [
        _homePreview(
          settings: config.settings,
          theme: theme,
          focus: FocusState(sections: sections),
          assetsRoot: '/nonexistent',
        ),
        const Positioned.fill(child: _ReleaseNotesHost()),
      ],
    );
  }

  /// Settings › Connections › WireGuard, import from a phone.
  Widget phoneImport(Widget dialog, {double uiScale = 1}) {
    return Stack(
      children: [
        _homePreview(
          settings: config.settings,
          theme: theme,
          focus: FocusState(sections: sections),
          assetsRoot: '/nonexistent',
        ),
        Positioned.fill(child: _PhoneImportHost(dialog, uiScale: uiScale)),
      ],
    );
  }

  Widget tileOptions({bool details = false, bool energy = false}) {
    return Stack(
      children: [
        _homePreview(
          settings: config.settings,
          theme: theme,
          focus: FocusState(sections: sections),
          assetsRoot: '/nonexistent',
        ),
        Positioned.fill(
          child: _OptionsHost(details: details, energy: energy),
        ),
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
      sections: sections,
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
      statusBar: config.settings.statusBar.copyWith(
        showClock: true,
        showDate: true,
      ),
      language: 'fr',
    ),
    theme: theme,
    focus: FocusState(sections: sections, tileIndex: 1),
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
  Widget scoped(Widget child, {double uiScale = 1, String language = 'en'}) =>
      LauncherScope(
        theme: theme,
        strings: AppStrings(language),
        assetsRoot: '',
        uiScale: uiScale,
        child: child,
      );

  Widget controllers(
    List<InputDeviceInfo> devices, {
    Map<String, ControllerBattery> batteries = const {},
    BluetoothState bluetoothState = const BluetoothUnavailable(),
    int selectedIndex = 0,
  }) => scoped(
    ControllersPage(
      devices: devices,
      batteries: batteries,
      bluetoothState: bluetoothState,
      selectedIndex: selectedIndex,
    ),
  );

  Widget controllersBluetooth() {
    const connected = InputDeviceInfo(
      eventPath: '/dev/input/event12',
      name: 'Xbox Wireless Controller',
      isGamepad: true,
    );
    return controllers(
      const [connected],
      batteries: const {
        '/dev/input/event12': ControllerBattery(
          name: 'Xbox Wireless Controller',
          percent: 82,
        ),
      },
      selectedIndex: 2,
      bluetoothState: const BluetoothReady(
        scanning: true,
        devices: [
          BluetoothDevice(
            address: '11:22:33:44:55:66',
            name: 'Xbox Wireless Controller',
            paired: true,
            connected: true,
            isGamepad: true,
            batteryPercent: 82,
          ),
          BluetoothDevice(
            address: 'AA:BB:CC:DD:EE:01',
            name: 'DualSense Wireless Controller',
            paired: true,
            isGamepad: true,
            batteryPercent: 64,
          ),
          BluetoothDevice(
            address: 'AA:BB:CC:DD:EE:02',
            name: '8BitDo Pro 2',
            isGamepad: true,
          ),
        ],
      ),
    );
  }

  Widget settings({
    bool onContent = false,
    bool learning = false,
    int categoryIndex = 0,
    int rowIndex = 0,
    int? editValue,
    FilePanel? browser,
    SettingsSubPage? subPage,
    List<String> gameFolders = const [
      '/home/thomas/Games',
      '/media/thomas/USB/Jeux',
    ],
    double uiScale = 1,
    SystemInfo system = const SystemInfo(),
    String? address,
    Size screenSize = const Size(1920, 1080),
    List<MenuEntry> applications = const [],
    bool screenBlanking = false,
    ChargeLimit chargeLimit = ChargeLimit.unsupported,
    bool hasBattery = false,
    bool ledControl = false,
    bool rumbleControl = false,
    bool hasControllerProfile = true,
    bool hasDesktopMode = true,
    EnhancementGaps missingEnhancements = const {},
    Map<String, String> enhancements = const {},
    String language = 'en',
    List<ConnectionEntry>? connections,
    WifiPage? wifiPage,
    List<InstalledApplication>? installed,
    ConnectivityStatus radios = ConnectivityStatus.unavailable,
    WifiState wifi = const WifiUnavailable(),
    BluetoothState bluetooth = const BluetoothUnavailable(),
    WireGuardState wireGuard = const WireGuardUnavailable(),
  }) {
    return scoped(
      uiScale: uiScale,
      language: language,
      SettingsPage(
        preview: (
          nav: SettingsNavState(
            categoryIndex: categoryIndex,
            cursor: onContent
                ? ContentCursor(
                    rowIndex,
                    subPage: subPage,
                    activity: switch (editValue) {
                      final value? => EditingValue(value),
                      null when learning => const LearningButton(),
                      null => const Browsing(),
                    },
                  )
                : const SidebarCursor(),
          ),
          view: SettingsView(
            guideBinding: Binding.guideButton(),
            gamepadCount: 1,
            detectedGames: '12 games',
            system: system,
            address: address,
            screenSize: screenSize,
            applications: applications,
            capabilities: MachineCapabilities(
              screenBlanking: screenBlanking,
              chargeLimit: chargeLimit.isSupported,
              hasBattery: hasBattery,
              ledControl: ledControl,
              rumbleControl: rumbleControl,
              hasControllerProfile: hasControllerProfile,
              hasDesktopMode: hasDesktopMode,
              missingEnhancements: missingEnhancements,
            ),
            chargeLimit: chargeLimit,
            radios: radios,
            wifi: wifi,
            bluetooth: bluetooth,
            wireGuard: wireGuard,
          ),
          settings: config.settings.copyWith(
            sources: config.settings.sources.copyWith(gameFolders: gameFolders),
            uiScale: uiScale,
            enhancements: enhancements,
          ),
          browser: browser,
          connections: connections,
          wifiPage: wifiPage,
          installed: installed,
        ),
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
      // Entrance fade and scale (`motion.slow`), indicator mid-track.
      settle: const Duration(milliseconds: 750),
      softShadows: true,
    ),
  );
  testWidgets(
    'home ultrawide 3440x1440',
    (t) => capture(t, 'home_3440x1440', 3440, 1440, home()),
  );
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
    'volume indicator 2560x1600',
    (t) => capture(
      t,
      'level_osd_volume_2560x1600',
      2560,
      1600,
      _levelOsdPreview(
        settings: config.settings,
        theme: theme,
        level: const LevelOsd(LevelKind.volume, .45),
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
    'release notes 1920x1080',
    (t) => capture(t, 'release_notes_1920x1080', 1920, 1080, releaseNotes()),
  );
  testWidgets(
    'phone import 1920x1080',
    (t) => capture(
      t,
      'phone_import_1920x1080',
      1920,
      1080,
      phoneImport(const PhoneImportDialog()),
    ),
  );
  testWidgets(
    'phone import, 150 % 1280x720',
    (t) => capture(
      t,
      'phone_import_ui_scale_150_1280x720',
      1280,
      720,
      phoneImport(const PhoneImportDialog(), uiScale: 1.5),
    ),
  );
  testWidgets(
    'received tunnel 1920x1080',
    (t) => capture(
      t,
      'tunnel_confirm_1920x1080',
      1920,
      1080,
      phoneImport(const TunnelConfirmDialog()),
    ),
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
    'home All software grid filtered 1920x1080',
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
  CatalogApplication game(String id, String title) => CatalogApplicationAdapter(
    namespace: 'local',
    sourceId: id,
    source: const CatalogSource(kind: CatalogSourceKind.manual),
    title: title,
    artwork: Uri.file('$_artDir/$id.png'),
    launchSpec: ApplicationLaunchSpec(executable: id),
  );

  Widget paused({LauncherModal? modal}) => overlay(
    title: 'RetroArch',
    artwork: Uri.file('$_artDir/retroarch.png'),
    pausedSince: _kNow.subtract(const Duration(minutes: 12)),
    modal: modal,
  );

  for (final (name, width, height) in const [
    ('overlay_1920x1080', 1920.0, 1080.0),
    ('overlay_2560x1600', 2560.0, 1600.0),
  ]) {
    testWidgets(
      'overlay local paused ${width.toInt()}x${height.toInt()}',
      (t) => capture(t, name, width, height, paused()),
    );
  }
  testWidgets(
    'switch game 1920x1080',
    (t) => capture(
      t,
      'switch_game_1920x1080',
      1920,
      1080,
      paused(
        modal: SwitchGameState([
          game('dolphin', 'Dolphin'),
          game('steam', 'Steam'),
          game('kodi', 'Kodi'),
        ]),
      ),
    ),
  );
  testWidgets(
    'close game confirm 1920x1080',
    (t) => capture(
      t,
      'close_game_confirm_1920x1080',
      1920,
      1080,
      paused(modal: const CloseGameState()),
    ),
  );
  Widget quickMenu({
    QuickItem selected = QuickRow.fpsLimit,
    bool advancedOpen = false,
    QuickSubMenu? expandedGraphics = QuickSubMenu.mako,
    bool graphicsExpertsOpen = false,
    bool inGame = true,
    QuickMenuTab tab = QuickMenuTab.controls,
    List<QuickPin> pins = const [],
    String? obstacle,
    Map<String, String> enhancements = const {},
    ScalingFilter scalingFilter = ScalingFilter.fsr,
    Color accent = const Color(0xFF38BDF8),
  }) {
    final quickTheme = LauncherTheme(accent: accent);
    return Stack(
      children: [
        _homePreview(
          settings: config.settings.copyWith(accent: accent),
          theme: quickTheme,
          focus: FocusState(sections: sections, tileIndex: 1),
          assetsRoot: '/nonexistent',
        ),
        Positioned.fill(
          child: _QuickMenuHost(
            menu: QuickMenuState(
              selected: selected,
              advancedOpen: advancedOpen,
              expandedGraphics: expandedGraphics,
              graphicsExpertsOpen: graphicsExpertsOpen,
              tab: tab,
            ),
            inGame: inGame,
            pins: pins,
            obstacle: obstacle,
            enhancements: enhancements,
            scalingFilter: scalingFilter,
            accent: accent,
          ),
        ),
      ],
    );
  }

  testWidgets(
    'quick menu 2560x1600',
    (t) => capture(t, 'quick_menu_2560x1600', 2560, 1600, quickMenu()),
  );
  testWidgets(
    'quick menu Deck Violet accent 2560x1600',
    (t) => capture(
      t,
      'quick_menu_accent_violet_2560x1600',
      2560,
      1600,
      quickMenu(accent: const Color(0xFFA78BFA)),
    ),
  );
  testWidgets(
    'quick menu brightness focused 2560x1600',
    (t) => capture(
      t,
      'quick_menu_brightness_2560x1600',
      2560,
      1600,
      quickMenu(selected: QuickRow.brightness),
    ),
  );
  testWidgets(
    'quick menu graphics tab mako 2560x1600',
    (t) => capture(
      t,
      'quick_menu_graphics_mako_2560x1600',
      2560,
      1600,
      quickMenu(
        tab: QuickMenuTab.graphics,
        selected: const QuickPin(makoOutput),
        scalingFilter: ScalingFilter.linear,
        enhancements: const {
          'mako': 'on',
          'mako_output': 'x2',
          'mako_quality': 'balanced',
          'optiscaler_upscaler': 'fsr31',
          'optiscaler_ratio': '1.5',
          'optiscaler_sharpness': '0.6',
        },
      ),
    ),
  );
  testWidgets(
    'quick menu graphics tab optiscaler 2560x1600',
    (t) => capture(
      t,
      'quick_menu_graphics_optiscaler_2560x1600',
      2560,
      1600,
      quickMenu(
        tab: QuickMenuTab.graphics,
        selected: QuickSectionToggle.optiscaler,
        expandedGraphics: QuickSubMenu.optiscaler,
        scalingFilter: ScalingFilter.linear,
        enhancements: const {
          'mako': 'on',
          'mako_output': 'x2',
          'optiscaler_upscaler': 'fsr31',
          'optiscaler_ratio': '1.5',
          'optiscaler_sharpness': '0.6',
        },
      ),
    ),
  );
  testWidgets(
    'quick menu perf tab 2560x1600',
    (t) => capture(
      t,
      'quick_menu_perf_tab_2560x1600',
      2560,
      1600,
      quickMenu(tab: QuickMenuTab.performance),
    ),
  );
  testWidgets(
    'quick menu with added options 1920x1080',
    (t) => capture(
      t,
      'quick_menu_enhancements_1920x1080',
      1920,
      1080,
      quickMenu(
        selected: const QuickPin(makoOutput),
        inGame: false,
        pins: const [QuickPin(makoOutput), QuickPin(makoOverlay)],
      ),
    ),
  );
  testWidgets(
    'quick menu option without effect on a Steam game 1920x1080',
    (t) => capture(
      t,
      'quick_menu_enhancement_blocked_1920x1080',
      1920,
      1080,
      quickMenu(
        selected: const QuickPin(makoOutput),
        pins: const [QuickPin(makoOutput)],
        obstacle: 'Off for Steam games',
      ),
    ),
  );
  final gameConfigCategoryIndex = kSettingsSchema.indexWhere(
    (c) => c.embedsGameConfig,
  );
  assert(gameConfigCategoryIndex >= 0);
  testWidgets(
    'game config embedded 1920x1080',
    (t) => capture(
      t,
      'game_config_embedded_1920x1080',
      1920,
      1080,
      scoped(
        const LauncherStyleScope.settings(child: GameConfigView()),
        language: 'fr',
      ),
    ),
  );
  for (final (name, missing, enhancements, row) in [
    (
      'settings_graphics_1920x1080',
      const {'mako_flatpak': EnhancementStatus.notInstalled},
      const {'fsr4': 'on', 'mako': 'on', 'mako_output': '120'},
      8,
    ),
    (
      'settings_graphics_missing_1920x1080',
      const {
        'fsr4': EnhancementStatus.notSetUp,
        'mako': EnhancementStatus.notInstalled,
      },
      const <String, String>{},
      1,
    ),
  ]) {
    testWidgets(
      name,
      (t) => capture(
        t,
        name,
        1920,
        1080,
        settings(
          categoryIndex: gameConfigCategoryIndex,
          rowIndex: row,
          onContent: true,
          language: 'fr',
          missingEnhancements: missing,
          enhancements: enhancements,
        ),
      ),
    );
  }
  for (final (name, width, height, uiScale) in const [
    ('help_bubble_1920x1080', 1920.0, 1080.0, 1.0),
    ('help_bubble_ui_scale_150_1280x720', 1280.0, 720.0, 1.5),
  ]) {
    testWidgets(
      name,
      (t) => capture(
        t,
        name,
        width,
        height,
        ProviderScope(
          overrides: [
            helpBubbleProvider.overrideWithValue(
              enhancementOptionHelp(makoOutput, const {}),
            ),
          ],
          child: Stack(
            fit: StackFit.expand,
            children: [
              settings(
                categoryIndex: gameConfigCategoryIndex,
                rowIndex: 8,
                onContent: true,
                language: 'fr',
                uiScale: uiScale,
                enhancements: const {'mako': 'on'},
              ),
              scoped(const HelpBubble(), uiScale: uiScale, language: 'fr'),
            ],
          ),
        ),
      ),
    );
  }
  testWidgets('every help text fits a small screen at 150 %', (t) async {
    t.view.physicalSize = const Size(1280, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    for (final item in buildGameConfigItems(includeResetAll: false)) {
      const gaps = {
        'fsr4': EnhancementStatus.notInstalled,
        'mako': EnhancementStatus.notInstalled,
        'mako_flatpak': EnhancementStatus.notInstalled,
      };
      final help = switch (item) {
        GameConfigPerfItem(:final field) => perfFieldHelp(field),
        GameConfigEnhancementItem(:final option) => enhancementOptionHelp(
          option,
          gaps,
        ),
        GameConfigEnhancementStatusItem(:final system) => enhancementSystemHelp(
          system,
          gaps,
        ),
        GameConfigControllerTargetItem() ||
        GameConfigGyroModeItem() ||
        GameConfigGyroActivationItem() ||
        GameConfigGyroSensitivityItem() ||
        GameConfigGyroInvertYItem() ||
        GameConfigPaddleItem() ||
        GameConfigResetAllItem() => null,
      };
      if (help == null) continue;
      await t.pumpWidget(
        ProviderScope(
          key: ObjectKey(item),
          overrides: [helpBubbleProvider.overrideWithValue(help)],
          child: MaterialApp(
            home: scoped(const HelpBubble(), uiScale: 1.5, language: 'fr'),
          ),
        ),
      );
      await t.pumpAndSettle();
      // The pad has no key to scroll it.
      final scrolls = t.stateList<ScrollableState>(find.byType(Scrollable));
      expect(scrolls, isNotEmpty);
      for (final scroll in scrolls) {
        expect(scroll.position.maxScrollExtent, 0, reason: item.label);
      }
    }
  });
  testWidgets(
    'quick menu advanced 2560x1600',
    (t) => capture(
      t,
      'quick_menu_advanced_2560x1600',
      2560,
      1600,
      quickMenu(selected: QuickRow.tdp, advancedOpen: true),
    ),
  );
  testWidgets(
    'quick menu home 1280x720',
    (t) => capture(
      t,
      'quick_menu_home_1280x720',
      1280,
      720,
      quickMenu(selected: QuickRow.wifi, inGame: false),
    ),
  );
  testWidgets(
    'home launching profile 1920x1080',
    (t) => capture(
      t,
      'home_launching_profile_1920x1080',
      1920,
      1080,
      ProviderScope(
        overrides: [
          perfProfileStoreProvider.overrideWithValue(
            MemoryPerfProfileStore()..write(
              const PerfProfiles(
                apps: {
                  'launching': GamePerfProfile(
                    fpsLimit: 60,
                    tdpWatts: 15,
                    scalingFilter: ScalingFilter.fsr,
                  ),
                },
              ),
            ),
          ),
        ],
        child: _homePreview(
          settings: config.settings,
          theme: theme,
          focus: FocusState(sections: sections),
          assetsRoot: '/nonexistent',
          launching: 'Prey',
        ),
      ),
      settle: const Duration(milliseconds: 750),
      softShadows: true,
    ),
  );
  testWidgets(
    'home launching with artwork 1920x1080',
    (t) => capture(
      t,
      'home_launching_artwork_1920x1080',
      1920,
      1080,
      ProviderScope(
        overrides: [
          perfProfileStoreProvider.overrideWithValue(
            MemoryPerfProfileStore()..write(
              const PerfProfiles(
                apps: {
                  'local:launching': GamePerfProfile(
                    fpsLimit: 60,
                    tdpWatts: 15,
                    scalingFilter: ScalingFilter.fsr,
                  ),
                },
              ),
            ),
          ),
        ],
        child: _homePreview(
          settings: config.settings,
          theme: theme,
          focus: FocusState(sections: sections),
          assetsRoot: '/nonexistent',
          launching: 'Afterglow',
          launchingArtwork: Uri.file(_landscapeArt),
        ),
      ),
      settle: const Duration(milliseconds: 750),
      softShadows: true,
      launchArtwork: _landscapeArt,
    ),
  );
  testWidgets(
    'home launching portrait cover, long title, 150 % 1280x720',
    (t) => capture(
      t,
      'home_launching_portrait_1280x720',
      1280,
      720,
      _homePreview(
        settings: config.settings.copyWith(uiScale: 1.5),
        theme: theme,
        focus: FocusState(sections: sections),
        assetsRoot: '/nonexistent',
        launching:
            'Afterglow: The Extraordinarily Long Chronicles of the Last '
            'Lighthouse Keeper — Definitive Anniversary Edition',
        launchingArtwork: Uri.file(_portraitArt),
      ),
      settle: const Duration(milliseconds: 750),
      softShadows: true,
      latched: 'local:launching',
      launchArtwork: _portraitArt,
      uiScale: 1.5,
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
    'tile options details with the power draw 1920x1080',
    (t) => capture(
      t,
      'options_details_energy_1920x1080',
      1920,
      1080,
      tileOptions(details: true, energy: true),
    ),
  );
  testWidgets(
    'home retained local session 1920x1080',
    (t) => capture(
      t,
      'home_retained_local_1920x1080',
      1920,
      1080,
      retainedHome(sections.first.entries[2]),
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
        sections.first.entries[2],
        prompt: SessionSwitchState(
          running: sections.first.entries[2],
          target: sections.first.entries[0],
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
    'controllers bluetooth hub 1920x1080',
    (t) => capture(
      t,
      'controllers_bluetooth_1920x1080',
      1920,
      1080,
      controllersBluetooth(),
    ),
  );
  int catIndex(String title) =>
      kSettingsSchema.indexWhere((c) => c.title == title);
  int rowIndexOf(String catTitle, String rowLabel) =>
      kSettingsSchema[catIndex(catTitle)].rows.indexWhere(
        (r) => r.label == rowLabel,
      );

  testWidgets(
    'profile settings 1920x1080',
    (t) => capture(
      t,
      'settings_profile_1920x1080',
      1920,
      1080,
      settings(rowIndex: rowIndexOf('Profile', 'Picture'), onContent: true),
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
        rowIndex: rowIndexOf('Profile', 'Choose a picture…'),
        onContent: true,
        browser: FilePanel(
          roots: const ['/home/thomas'],
          path: '/home/thomas/Photos',
          folders: const ['/home/thomas/Photos/Vacances'],
          files: const [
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
      settings(categoryIndex: catIndex('Controllers')),
    ),
  );
  testWidgets(
    'settings content focused 1920x1080',
    (t) => capture(
      t,
      'settings_content_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Controllers'),
        rowIndex: rowIndexOf('Controllers', 'Connected controllers'),
        onContent: true,
        rumbleControl: true,
        ledControl: true,
      ),
    ),
  );
  testWidgets(
    'settings learning 1920x1080',
    (t) => capture(
      t,
      'settings_learning_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Controllers'),
        rowIndex: rowIndexOf('Controllers', 'Guide button'),
        onContent: true,
        learning: true,
      ),
    ),
  );
  testWidgets(
    'Home settings, tile order selected 1920x1080',
    (t) => capture(
      t,
      'settings_appearance_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Home'),
        rowIndex: rowIndexOf('Home', 'Tile order'),
        onContent: true,
      ),
    ),
  );
  for (final (name, battery) in [
    (
      'charging',
      const BatteryStatus(percent: 64, charge: BatteryCharge.charging),
    ),
    ('low', const BatteryStatus(percent: 11)),
  ]) {
    testWidgets(
      'status bar battery $name 2560x1600',
      (t) => capture(
        t,
        'status_battery_${name}_2560x1600',
        2560,
        1600,
        _homePreview(
          settings: config.settings.copyWith(
            statusBar: config.settings.statusBar.copyWith(showClock: true),
          ),
          theme: theme,
          focus: FocusState(sections: sections, tileIndex: 1),
          assetsRoot: '/nonexistent',
          battery: battery,
        ),
      ),
    );
  }
  testWidgets(
    'system status strip 1920x1080',
    (t) => capture(
      t,
      'system_status_strip_1920x1080',
      1920,
      1080,
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() => _kNow),
          ..._stripBatteries,
        ],
        child: scoped(
          ModalScope(
            builder: (context) => Align(
              alignment: Alignment.centerRight,
              child: Container(
                width: context.style.modal.sidePanelWidth,
                height: double.infinity,
                decoration: context.style.surfaces.sidePanel,
                child: const Column(children: [SystemStatusStrip()]),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  testWidgets(
    'home status bar 1920x1080',
    (t) => capture(t, 'home_status_bar_1920x1080', 1920, 1080, homeStatusBar()),
  );
  testWidgets(
    'Home settings, status bar sub-menu clock selected 1920x1080',
    (t) => capture(
      t,
      'settings_status_bar_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Home'),
        onContent: true,
        subPage: SubMenuSubPage(rowIndexOf('Home', 'Status bar')),
      ),
    ),
  );
  testWidgets(
    'Accent colour being set 1920x1080',
    (t) => capture(
      t,
      'settings_accent_editing_1920x1080',
      1920,
      1080,
      // Editor position 2 (Purple) over the stored cyan.
      settings(
        categoryIndex: catIndex('Appearance'),
        rowIndex: rowIndexOf('Appearance', 'Accent colour'),
        onContent: true,
        editValue: 2,
      ),
    ),
  );
  testWidgets(
    'Tiles per row being set 1920x1080',
    (t) => capture(
      t,
      'settings_row_limit_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Home'),
        rowIndex: rowIndexOf('Home', 'Tiles per row'),
        onContent: true,
        editValue: 24,
      ),
    ),
  );
  testWidgets(
    'Interface size being set 1920x1080',
    (t) => capture(
      t,
      'settings_ui_scale_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Appearance'),
        rowIndex: rowIndexOf('Appearance', 'Interface size'),
        onContent: true,
        editValue: 125,
      ),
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
        settings: config.settings.copyWith(
          uiScale: 1.5,
          statusBar: config.settings.statusBar.copyWith(showDate: true),
        ),
        theme: theme,
        focus: FocusState(sections: sections, tileIndex: 1),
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
      settings(
        categoryIndex: catIndex('Appearance'),
        rowIndex: rowIndexOf('Appearance', 'Interface size'),
        onContent: true,
        uiScale: 1.5,
      ),
    ),
  );
  testWidgets(
    'Power & display settings, screen off selected 1920x1080',
    (t) => capture(
      t,
      'settings_screen_off_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Power & display'),
        rowIndex: rowIndexOf('Power & display', 'Screen off'),
        onContent: true,
        screenBlanking: true,
      ),
    ),
  );
  testWidgets(
    'Power & display settings, charge limit selected 1920x1080',
    (t) => capture(
      t,
      'settings_charge_limit_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Power & display'),
        rowIndex: rowIndexOf('Power & display', 'Charge limit'),
        onContent: true,
        screenBlanking: true,
        chargeLimit: ChargeLimit.on,
        hasBattery: true,
        language: 'fr',
      ),
    ),
  );
  testWidgets(
    'Appearance settings, accent colour selected 1920x1080',
    (t) => capture(
      t,
      'settings_appearance_accent_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Appearance'),
        rowIndex: rowIndexOf('Appearance', 'Accent colour'),
        onContent: true,
      ),
    ),
  );
  testWidgets(
    'Audio settings, volume selected 1920x1080',
    (t) => capture(
      t,
      'settings_appearance_volume_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Audio'),
        rowIndex: rowIndexOf('Audio', 'Effect volume'),
        onContent: true,
      ),
    ),
  );
  testWidgets(
    'System information sub-menu 1920x1080',
    (t) => capture(
      t,
      'settings_about_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('System'),
        onContent: true,
        subPage: SubMenuSubPage(rowIndexOf('System', 'System information')),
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
    'Library settings 1920x1080',
    (t) => capture(
      t,
      'settings_games_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Library'),
        rowIndex: rowIndexOf('Library', 'Automatic sources'),
        onContent: true,
      ),
    ),
  );
  testWidgets(
    'Game folders sub-page 1920x1080',
    (t) => capture(
      t,
      'settings_game_folders_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Library'),
        onContent: true,
        rowIndex: 1,
        subPage: GameFoldersSubPage(rowIndexOf('Library', 'Game folders')),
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
        categoryIndex: catIndex('Library'),
        onContent: true,
        subPage: GameFoldersSubPage(rowIndexOf('Library', 'Game folders')),
        browser: FilePanel(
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

  Widget connections({
    int rowIndex = 1,
    ConnectionList? list,
    List<ConnectionEntry>? entries,
    WifiPage? wifiPage,
  }) => settings(
    language: 'fr',
    categoryIndex: catIndex('Connections'),
    onContent: true,
    rowIndex: rowIndex,
    subPage: switch ((list, wifiPage)) {
      (_, final page?) => WifiNetworkSubPage(
        page.network.ssid,
        ConnectionsSubPage(
          ConnectionList.wifi,
          rowIndexOf('Connections', ConnectionList.wifi.title),
        ),
      ),
      (final list?, _) => ConnectionsSubPage(
        list,
        rowIndexOf('Connections', list.title),
      ),
      _ => null,
    },
    connections: entries,
    wifiPage: wifiPage,
    radios: const ConnectivityStatus(wifi: true, bluetooth: true),
    wifi: _wifi,
    bluetooth: _bluetooth,
    wireGuard: _tunnels,
  );

  testWidgets(
    'Connections settings 1920x1080',
    (t) =>
        capture(t, 'settings_connections_1920x1080', 1920, 1080, connections()),
  );
  testWidgets(
    'Wi-Fi networks 1920x1080',
    (t) => capture(
      t,
      'settings_wifi_1920x1080',
      1920,
      1080,
      connections(list: ConnectionList.wifi, entries: wifiEntries(_wifi)),
    ),
  );
  const wifiPage = WifiPage(
    WifiNetwork(
      ssid: 'Freebox-4F2A',
      saved: true,
      link: ConnectionLink.connected,
      band: WifiBand.ghz5,
      bands: {WifiBand.ghz2, WifiBand.ghz5, WifiBand.ghz6},
      stays: true,
    ),
    WifiDetails(
      signalPercent: 82,
      band: WifiBand.ghz5,
      frequencyMhz: 5260,
      channel: 52,
      speedMbps: 1201,
      protection: WifiProtection.wpa2Wpa3,
      address: '192.168.1.42',
      gateway: '192.168.1.254',
      dns: ['192.168.1.254'],
      hardwareAddress: '02:00:00:4F:2A:01',
    ),
  );
  for (final (name, row) in [('', 1), ('_stays', 2), ('_bottom', 11)]) {
    testWidgets(
      'Wi-Fi network page$name 1920x1080',
      (t) => capture(
        t,
        'settings_wifi_network${name}_1920x1080',
        1920,
        1080,
        connections(rowIndex: row, wifiPage: wifiPage),
      ),
    );
  }
  testWidgets(
    'help of a Wi-Fi network 1920x1080',
    (t) => capture(
      t,
      'settings_wifi_stays_help_1920x1080',
      1920,
      1080,
      scoped(
        Stack(
          fit: StackFit.expand,
          children: [
            connections(rowIndex: 2, wifiPage: wifiPage),
            HelpBubblePanel(help: wifiPage.help(WifiPageItem.stays)!),
          ],
        ),
        language: 'fr',
      ),
    ),
  );
  testWidgets(
    'Wi-Fi band 1920x1080',
    (t) => capture(
      t,
      'settings_wifi_band_1920x1080',
      1920,
      1080,
      ProviderScope(
        overrides: [
          modalProvider.overrideWithBuild(
            (ref, notifier) =>
                WifiBandState(wifiPage.network, WifiBand.automatic),
          ),
        ],
        child: scoped(
          Stack(
            fit: StackFit.expand,
            children: [
              connections(wifiPage: wifiPage),
              const WifiBandDialog(),
            ],
          ),
          language: 'fr',
        ),
      ),
    ),
  );
  testWidgets(
    'Bluetooth devices 1920x1080',
    (t) => capture(
      t,
      'settings_bluetooth_1920x1080',
      1920,
      1080,
      connections(
        list: ConnectionList.bluetooth,
        entries: bluetoothEntries(_bluetooth),
      ),
    ),
  );
  testWidgets(
    'WireGuard without a tunnel 1920x1080',
    (t) => capture(
      t,
      'settings_wireguard_empty_1920x1080',
      1920,
      1080,
      connections(
        rowIndex: 0,
        list: ConnectionList.wireGuard,
        entries: tunnelEntries(const WireGuardReady([])),
      ),
    ),
  );

  // Added applications: with and without artwork, long command included.
  final applications = <MenuEntry>[
    MenuEntry(
      id: 'manual-nightjar',
      title: 'Nightjar',
      exec: 'flatpak',
      args: const ['run', 'io.github.ramazankara.nightjar'],
      icon: '$_artDir/kodi.png',
      badge: 'TV',
    ),
    MenuEntry(
      id: 'manual-retroarch',
      title: 'RetroArch',
      exec: 'retroarch',
      icon: '$_artDir/retroarch.png',
    ),
    const MenuEntry(
      id: 'manual-celeste',
      title: 'Celeste',
      exec: '/home/thomas/Games/Celeste/Celeste',
      cwd: '/home/thomas/Games/Celeste',
    ),
    const MenuEntry(
      id: 'manual-hades',
      title: 'Hades',
      exec: 'umu-run',
      args: ['/media/thomas/USB/Jeux/Hades II (Early Access)/x64/Hades2.exe'],
    ),
    for (final (name, art) in [
      ('Dolphin', 'dolphin'),
      ('Firefox', 'firefox'),
      ('mGBA', 'mgba'),
      ('PPSSPP', 'ppsspp'),
    ])
      MenuEntry(
        id: 'manual-$art',
        title: name,
        exec: art,
        icon: '$_artDir/$art.png',
      ),
  ];
  Widget applicationsPage({
    int rowIndex = 1,
    List<MenuEntry>? entries,
    SettingsSubPage? subPage,
    int? editValue,
    double uiScale = 1,
    Size screenSize = const Size(1920, 1080),
  }) => settings(
    categoryIndex: catIndex('Applications'),
    onContent: true,
    rowIndex: rowIndex,
    applications: entries ?? applications,
    subPage: subPage,
    editValue: editValue,
    uiScale: uiScale,
    screenSize: screenSize,
  );
  const nightjar = ApplicationSubPage('manual-nightjar', 1);

  // The list an application is added from.
  InstalledApplication found(
    CatalogSourceKind kind,
    String title, {
    String? art,
    String? path,
    InstalledStatus status = InstalledStatus.available,
  }) => InstalledApplication(
    kind: kind,
    application: SourceApplication(
      sourceId: path ?? title,
      title: title,
      launchSpec: const ApplicationLaunchSpec(executable: 'x'),
    ),
    artwork: art == null ? null : '$_artDir/$art.png',
    status: status,
  );
  final installed = [
    found(CatalogSourceKind.flatpak, 'Dolphin', art: 'dolphin'),
    found(CatalogSourceKind.desktop, 'Firefox', art: 'firefox'),
    found(
      CatalogSourceKind.pcGame,
      'Hollow Knight',
      path: '/home/thomas/Games/Hollow Knight/hollow_knight.exe',
    ),
    found(
      CatalogSourceKind.flatpak,
      'Kodi',
      art: 'kodi',
      status: InstalledStatus.added,
    ),
    found(CatalogSourceKind.desktop, 'Longshot Launcher'),
    found(
      CatalogSourceKind.flatpak,
      'RetroArch',
      art: 'retroarch',
      status: InstalledStatus.automatic,
    ),
    found(CatalogSourceKind.flatpak, 'VacuumTube'),
  ];
  for (final (name, title, rowIndex, list) in [
    ('settings_add_application', 'add an application', 2, installed),
    (
      'settings_add_application_file',
      'add an application, file browser row',
      installed.length,
      installed,
    ),
    (
      'settings_add_application_empty',
      'add an application, nothing installed',
      0,
      const <InstalledApplication>[],
    ),
  ]) {
    testWidgets(
      '$title 1920x1080',
      (t) => capture(
        t,
        '${name}_1920x1080',
        1920,
        1080,
        settings(
          categoryIndex: catIndex('Applications'),
          onContent: true,
          rowIndex: rowIndex,
          subPage: const AddApplicationSubPage(0),
          installed: list,
          language: 'fr',
        ),
      ),
    );
  }

  for (final (name, title, page) in [
    ('settings_applications', 'applications list', applicationsPage()),
    (
      'settings_applications_empty',
      'no application',
      applicationsPage(rowIndex: 0, entries: const []),
    ),
    (
      'settings_application_page',
      'application sub-page, top',
      applicationsPage(rowIndex: 0, subPage: nightjar),
    ),
    (
      'settings_application_page_launch',
      'application sub-page, Guide button being set',
      applicationsPage(
        rowIndex: ApplicationField.guideButton.index,
        subPage: nightjar,
        editValue: 1,
      ),
    ),
    (
      'settings_application_page_bottom',
      'application sub-page, scrolled to the end',
      applicationsPage(
        rowIndex: ApplicationField.remove.index,
        subPage: nightjar,
      ),
    ),
  ]) {
    testWidgets(
      '$title 1920x1080',
      (t) => capture(t, '${name}_1920x1080', 1920, 1080, page),
    );
  }
  testWidgets(
    'application sub-page at 150 % on a small screen 1280x720',
    (t) => capture(
      t,
      'settings_application_page_150_1280x720',
      1280,
      720,
      applicationsPage(
        rowIndex: ApplicationField.image.index,
        subPage: nightjar,
        uiScale: 1.5,
        screenSize: const Size(1280, 720),
      ),
      uiScale: 1.5,
    ),
  );
  testWidgets(
    'removal confirmation 1920x1080',
    (t) => capture(
      t,
      'settings_remove_confirm_1920x1080',
      1920,
      1080,
      ProviderScope(
        overrides: [
          modalProvider.overrideWithBuild(
            (ref, notifier) => const RemoveConfirmState(
              RemoveTarget.application,
              'manual-nightjar',
              name: 'Nightjar',
            ),
          ),
        ],
        child: scoped(
          Stack(
            fit: StackFit.expand,
            children: [
              applicationsPage(
                rowIndex: ApplicationField.remove.index,
                subPage: nightjar,
              ),
              const RemoveConfirmDialog(),
            ],
          ),
        ),
      ),
    ),
  );

  TextEntryState entry(
    TextKeyboardModel keyboard, {
    String title = 'Arguments',
    int? maxLength,
  }) => TextEntryState(
    TextEntryRequest(
      title: title,
      maxLength: maxLength,
      placeholder: title == 'Nom' ? 'Nom de l’application' : 'Aucun argument',
    ),
    keyboard,
  );

  for (final (name, size, uiScale, keyboard) in [
    (
      'keyboard_letters_1920x1080',
      const Size(1920, 1080),
      1.0,
      TextKeyboardModel(
        text: 'Les Aventures de Zoé',
        maxLength: 40,
        alphabet: KeyboardAlphabet.azerty,
      ).focus(2, 1),
    ),
    (
      'keyboard_symbols_1920x1080',
      const Size(1920, 1080),
      1.0,
      TextKeyboardModel(
        text:
            'run --branch=stable --arch=x86_64 --command=retroarch '
            '--file-forwarding org.libretro.RetroArch @@ \$HOME/roms @@',
        alphabet: KeyboardAlphabet.azerty,
      ).toggleLayer().focus(1, 0),
    ),
    (
      'keyboard_ui_scale_150_1280x720',
      const Size(1280, 720),
      1.5,
      TextKeyboardModel(alphabet: KeyboardAlphabet.azerty),
    ),
    (
      'keyboard_shift_2560x1600',
      const Size(2560, 1600),
      1.0,
      TextKeyboardModel(
        text: 'PC',
        maxLength: 6,
      ).cycleShift().cycleShift().focus(5, 4),
    ),
  ]) {
    testWidgets(
      'virtual keyboard $name',
      (t) => capture(
        t,
        name,
        size.width,
        size.height,
        _keyboardPreview(
          theme: theme,
          uiScale: uiScale,
          entry: entry(
            keyboard,
            title: name.contains('symbols') ? 'Arguments' : 'Nom',
            maxLength: keyboard.maxLength,
          ),
          page: settings(onContent: true, uiScale: uiScale, screenSize: size),
        ),
        settle: const Duration(milliseconds: 500),
      ),
    );
  }
}

/// The virtual keyboard frozen over Settings, as the shell draws it.
Widget _keyboardPreview({
  required LauncherTheme theme,
  required TextEntryState entry,
  required Widget page,
  double uiScale = 1,
}) => ProviderScope(
  overrides: [
    themeProvider.overrideWithValue(theme),
    stringsProvider.overrideWithValue(const AppStrings('fr')),
    settingsProvider.overrideWithValue(Settings(uiScale: uiScale)),
    assetsRootProvider.overrideWithValue('/nonexistent'),
    textEntryProvider.overrideWith(() => _FixedTextEntry(entry)),
  ],
  child: Stack(fit: StackFit.expand, children: [page, const TextEntryLayer()]),
);

class _FixedTextEntry extends TextEntryNotifier {
  _FixedTextEntry(this.entry);
  final TextEntryState entry;
  @override
  TextEntryState? build() => entry;
}

class _OverlayHost extends StatelessWidget {
  const _OverlayHost({
    required this.title,
    this.artwork,
    this.pausedSince,
    this.modal,
  });

  final LauncherModal? modal;

  final String title;
  final Uri? artwork;
  final DateTime? pausedSince;
  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(
          LauncherTheme(accent: const Color(0xFF38BDF8)),
        ),
        overlayProvider.overrideWith(_PreviewOverlay.new),
        ..._stripBatteries,
        clockProvider.overrideWithValue(() => _kNow),
        modalProvider.overrideWith(() => _FixedModal(modal)),
        guideApplicationIdProvider.overrideWithValue('local:retroarch'),
        switchCandidatesProvider.overrideWithValue([
          const CatalogApplicationAdapter(
            namespace: 'local',
            sourceId: 'dolphin',
            source: CatalogSource(kind: CatalogSourceKind.manual),
            title: 'Dolphin',
            launchSpec: ApplicationLaunchSpec(executable: 'dolphin'),
          ),
        ]),
        launchHistoryStoreProvider.overrideWithValue(
          MemoryLaunchHistoryStore.records([
            LaunchRecord(
              'local:retroarch',
              at: _kNow.subtract(const Duration(hours: 1, minutes: 12)),
            ),
          ]),
        ),
      ],
      child: LauncherScopeHost(
        child: Stack(
          fit: StackFit.expand,
          children: [
            OverlayMenu(
              appTitle: title,
              artwork: artwork,
              pausedSince: pausedSince,
            ),
            const SwitchGameDialog(),
            const CloseGameDialog(),
          ],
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
  Uri? launchingArtwork,
  List<LaunchRecord> history = const [],
  Map<String, Duration> playTime = const {},
}) => ProviderScope(
  overrides: [
    playTimeStoreProvider.overrideWithValue(MemoryPlayTimeStore(playTime)),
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
    catalogApplicationsProvider.overrideWithValue([
      if (launchingArtwork != null)
        CatalogApplicationAdapter(
          namespace: 'local',
          sourceId: 'launching',
          source: const CatalogSource(kind: CatalogSourceKind.manual),
          title: launching!,
          artwork: launchingArtwork,
          launchSpec: const ApplicationLaunchSpec(executable: 'launching'),
        ),
    ]),
    lifecycleSnapshotProvider.overrideWith(
      (ref) => Stream.value(
        launching == null
            ? null
            : FollowedSession(
                state: LifecycleState.starting,
                launching: true,
                applicationId: launchingArtwork == null
                    ? 'launching'
                    : 'local:launching',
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

/// The volume / brightness indicator frozen over the home.
Widget _levelOsdPreview({
  required Settings settings,
  required LauncherTheme theme,
  required LevelOsd level,
  required Widget home,
}) => ProviderScope(
  overrides: [
    settingsProvider.overrideWithValue(settings),
    themeProvider.overrideWithValue(theme),
    levelOsdProvider.overrideWith(() => _FixedLevel(level)),
  ],
  child: Stack(
    children: [
      home,
      const Positioned(left: 0, top: 0, child: LevelOsdLayer()),
    ],
  ),
);

class _FixedLevel extends LevelOsdNotifier {
  _FixedLevel(this.level);
  final LevelOsd level;
  @override
  LevelOsd? build() => level;
}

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

  @override
  Future<void> dispose() async {}
}

class _FixedBatteries implements ControllerBatteryPort {
  const _FixedBatteries(this.value);
  final List<ControllerBattery> value;
  @override
  Stream<List<ControllerBattery>> watch({bool periodic = true}) =>
      Stream.value(value);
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

class _FixedModal extends ModalNotifier {
  _FixedModal(this.modal);
  final LauncherModal? modal;
  @override
  LauncherModal? build() => modal;
}

class _FixedQuickSettings extends QuickSettingsNotifier {
  @override
  QuickSettings build() => const QuickSettings(
    brightness: 0.65,
    volume: 0.4,
    profiles: ['low-power', 'balanced', 'performance', 'custom'],
    profile: 'custom',
    tdp: TdpRange(min: 4, max: 30, current: 15),
    gpuClock: GpuClockRange(min: 800, max: 2700, current: 800, manual: false),
  );
}

class _FixedConnectivity extends ConnectivityNotifier {
  @override
  ConnectivityStatus build() =>
      const ConnectivityStatus(wifi: true, bluetooth: false);
}

class _FixedTunnels extends WireGuardNotifier {
  @override
  WireGuardState build() => _tunnels;
}

const _tunnels = WireGuardReady([
  WireGuardTunnel(id: '1', name: 'maison', link: ConnectionLink.connected),
  WireGuardTunnel(id: '2', name: 'bureau'),
]);

const _wifi = WifiReady([
  WifiNetwork(
    ssid: 'Freebox-4F2A',
    saved: true,
    link: ConnectionLink.connected,
  ),
  WifiNetwork(
    ssid: 'Maison',
    bars: 2,
    saved: true,
    band: WifiBand.ghz5,
    bands: {WifiBand.ghz2, WifiBand.ghz5, WifiBand.ghz6},
  ),
  WifiNetwork(ssid: 'Bibliothèque', bars: 1, security: WifiSecurity.open),
  WifiNetwork(ssid: 'eduroam', bars: 2, security: WifiSecurity.unsupported),
  WifiNetwork(ssid: 'Livebox-A1C0', bars: 1),
]);

const _bluetooth = BluetoothReady(
  scanning: false,
  devices: [
    BluetoothDevice(
      address: 'AA:BB:CC:DD:EE:01',
      name: 'WH-1000XM5',
      paired: true,
      connected: true,
      batteryPercent: 80,
    ),
    BluetoothDevice(
      address: 'AA:BB:CC:DD:EE:02',
      name: 'Xbox Wireless Controller',
      paired: true,
      isGamepad: true,
    ),
  ],
);

class _FixedSensors extends PadSensorsNotifier {
  @override
  PadSensors build() => const PadSensors(touchpad: true, gyroscope: false);
}

class _FixedMissing extends MissingEnhancementsNotifier {
  _FixedMissing(this._missing);

  final Map<String, EnhancementStatus> _missing;

  @override
  ValueMap<String, EnhancementStatus> build() => ValueMap(_missing);
}

class _QuickMenuHost extends StatelessWidget {
  const _QuickMenuHost({
    required this.menu,
    required this.inGame,
    required this.pins,
    this.obstacle,
    this.enhancements = const {},
    this.scalingFilter = ScalingFilter.fsr,
    this.accent = const Color(0xFF38BDF8),
  });

  final List<QuickPin> pins;
  final String? obstacle;
  final Map<String, String> enhancements;
  final ScalingFilter scalingFilter;
  final Color accent;

  final QuickMenuState menu;
  final bool inGame;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(LauncherTheme(accent: accent)),
        stringsProvider.overrideWithValue(const AppStrings('fr')),
        quickMenuStateProvider.overrideWithValue(menu),
        quickPinsProvider.overrideWithValue(ValueList(pins)),
        quickPinObstacleProvider.overrideWith((ref, option) => obstacle),
        missingEnhancementsProvider.overrideWith(() => _FixedMissing(const {})),
        if (enhancements.isNotEmpty)
          quickEnhancementsProvider.overrideWithValue(
            EnhancementValues(enhancements),
          ),

        clockProvider.overrideWithValue(() => _kNow),
        ..._stripBatteries,
        quickSettingsProvider.overrideWith(_FixedQuickSettings.new),
        connectivityProvider.overrideWith(_FixedConnectivity.new),
        wireGuardProvider.overrideWith(_FixedTunnels.new),
        wireGuardFollowerProvider.overrideWithValue(null),
        padSensorsProvider.overrideWith(_FixedSensors.new),
        perfMenuProvider.overrideWith(
          () => _FixedPerfMenu(inGame: inGame, scalingFilter: scalingFilter),
        ),
        gameUsageProvider.overrideWith(() => _FixedUsage(inGame: inGame)),
        systemMonitorProvider.overrideWith(_FixedSystemMonitor.new),
      ],
      child: const LauncherScopeHost(child: QuickMenu()),
    );
  }
}

class _FixedSystemMonitor extends SystemMonitorNotifier {
  @override
  SystemTelemetry? build() => SystemTelemetry(
    cpuPercent: 42,
    corePercents: const [58, 35, 62, 24, 48, 30, 52, 27],
    gpuPercent: 78,
    gpuClockMhz: 1800,
    ramUsedBytes: (11.2 * 1024 * 1024 * 1024).round(),
    ramTotalBytes: 16 * 1024 * 1024 * 1024,
    vramUsedBytes: (3.4 * 1024 * 1024 * 1024).round(),
    vramTotalBytes: 8 * 1024 * 1024 * 1024,
    cpuTempC: 68,
    gpuTempC: 64,
    apuPowerWatts: 18.5,
    fanRpm: 3850,
  );
}

class _FixedPerfMenu extends PerfMenuNotifier {
  _FixedPerfMenu({
    required this.inGame,
    this.scalingFilter = ScalingFilter.fsr,
  });
  final bool inGame;
  final ScalingFilter scalingFilter;

  @override
  PerfMenuState build() => PerfMenuState(
    display: DisplayPerfState(
      fpsLimit: 60,
      scalingFilter: scalingFilter,
      sharpness: 14,
    ),
    overlay: PerfOverlayLevel.off,
    overlayAvailable: true,
    appId: inGame ? 'steam:480490' : null,
    appTitle: inGame ? 'Prey' : null,
    hasOverride: inGame,
  );
}

class _FixedUsage extends GameUsageNotifier {
  _FixedUsage({required this.inGame});
  final bool inGame;

  @override
  GameUsage? build() =>
      inGame ? const GameUsage(cpuPercent: 23, memoryBytes: 4509715661) : null;
}

class _PowerHost extends StatelessWidget {
  const _PowerHost();

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(
          LauncherTheme(accent: const Color(0xFF38BDF8)),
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
          LauncherTheme(accent: const Color(0xFF38BDF8)),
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

class _FixedPhoneLink extends PhoneImportLink {
  @override
  String? build() => 'http://192.168.1.50:43210/k7m2p9qrst';
}

class _PhoneImportHost extends StatelessWidget {
  const _PhoneImportHost(this.dialog, {required this.uiScale});

  final Widget dialog;
  final double uiScale;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(
          LauncherTheme(accent: const Color(0xFF38BDF8)),
        ),
        stringsProvider.overrideWithValue(const AppStrings('fr')),
        settingsProvider.overrideWithValue(Settings(uiScale: uiScale)),
        phoneImportProvider.overrideWithValue(const PhoneImportState()),
        phoneImportLinkProvider.overrideWith(_FixedPhoneLink.new),
        tunnelConfirmProvider.overrideWithValue(
          TunnelConfirmState(
            WireGuardConfig.parse(name: 'maison', text: wireGuardSample),
          ),
        ),
      ],
      child: LauncherScopeHost(child: dialog),
    );
  }
}

class _ReleaseNotesHost extends StatelessWidget {
  const _ReleaseNotesHost();

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(
          LauncherTheme(accent: const Color(0xFF38BDF8)),
        ),
        releaseNotesProvider.overrideWithValue(
          const ReleaseNotesState(
            AvailableUpdate(
              version: '0.2.0',
              tagName: 'v0.2.0',
              notes:
                  'Nouveautés :\n\n- réseau : Wi-Fi et WireGuard\n'
                  '- menu rapide : limite d’images par seconde\n\n'
                  'Corrections :\n\n- écran rallumé après un plantage',
              downloadUrl: 'https://example.invalid/a',
              sha256Url: 'https://example.invalid/a.sha256',
            ),
          ),
        ),
      ],
      child: const LauncherScopeHost(child: ReleaseNotesDialog()),
    );
  }
}

class _OptionsHost extends StatelessWidget {
  const _OptionsHost({required this.details, required this.energy});

  final bool details;
  final bool energy;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(
          LauncherTheme(accent: const Color(0xFF38BDF8)),
        ),
        if (energy) ...[
          batteryPortProvider.overrideWithValue(
            const _FixedBattery(
              BatteryStatus(percent: 64, fullWattHours: 49.2),
            ),
          ),
          energyLogStoreProvider.overrideWithValue(
            MemoryEnergyLogStore({
              'local:retroarch': GameEnergy(const {
                15: PowerAverage(minutes: 90, watts: 19.2, gpuPercent: 97),
                10: PowerAverage(minutes: 40, watts: 13.6, gpuPercent: 99),
              }),
            }),
          ),
        ],
        optionsMenuProvider.overrideWithValue(
          OptionsMenuState(
            node: const CatalogApplicationAdapter(
              namespace: 'local',
              sourceId: 'retroarch',
              source: CatalogSource(kind: CatalogSourceKind.manual),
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

/// What the status strip of the side panels shows in the captures.
final _stripBatteries = [
  batteryPortProvider.overrideWithValue(
    const _FixedBattery(
      BatteryStatus(percent: 64, remaining: Duration(hours: 2, minutes: 10)),
    ),
  ),
  controllerBatteryPortProvider.overrideWithValue(
    const _FixedBatteries([
      ControllerBattery(name: 'Xbox', percent: 80),
      ControllerBattery(name: '8BitDo', percent: 12, charging: true),
    ]),
  ),
];
