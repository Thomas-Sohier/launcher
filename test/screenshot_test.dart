// Headless UI capture ("front" preview) — renders the real widget tree and
// writes PNG goldens. Run with:
//   flutter test --update-goldens test/screenshot_test.dart
// The PNGs land in test/goldens/. References are updated only with --update-goldens.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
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
import 'package:switch_launcher/src/features/audio/application/audio_route_port.dart';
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
import 'package:switch_launcher/src/features/controllers/application/legion_go_battery_parser.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/models/detected_controllers.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_viewer_provider.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/application/linux_frame_rate.dart';
import 'package:switch_launcher/src/features/energy/models/game_energy.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/enhancements/models/mako.dart';
import 'package:switch_launcher/src/features/enhancements/models/optiscaler.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_view.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/help/help_bubble.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/folder_tile_preview.dart';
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
import 'package:switch_launcher/src/features/power/models/power_menu_state.dart';
import 'package:switch_launcher/src/features/power/presentation/power_confirm_dialog.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';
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
import 'package:switch_launcher/src/features/settings/presentation/phone_import_dialogs.dart';
import 'package:switch_launcher/src/features/settings/presentation/remove_confirm_dialog.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/wifi_band_dialog.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/features/text_entry/application/text_entry_provider.dart';
import 'package:switch_launcher/src/features/text_entry/presentation/text_entry_layer.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';
import 'package:switch_launcher/src/features/update/models/release_notes_state.dart';
import 'package:switch_launcher/src/features/update/presentation/release_notes_dialog.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/dock_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/frame_rate_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/level_osd_provider.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/system_monitor_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/level_osd.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

import 'support/bundled_fonts.dart';
import 'support/game_config_items.dart';
import 'support/game_config_preview.dart';
import 'support/wireguard_samples.dart';

/// Where generated test art is written; entries point their `icon` here.
final String _artDir = '${Directory.current.path}/test/fixtures/art';

/// The instant the captures are frozen at: the status bar clock and the
/// "paused for" header both read it.
final DateTime _kNow = DateTime(2026, 10, 22, 15, 7);

/// Top bar of the Settings captures, as on the mock-ups.
final _barStatus = SettingsBarStatus(
  tunnel: 'maison',
  network: const NetworkWireless(signal: .8),
  battery: const BatteryStatus(percent: 64),
  now: () => _kNow,
);

const _activity = ActivityStats(
  totalPlayTime: Duration(hours: 150),
  playedGamesCount: 6,
  topGames: [
    GameActivityEntry(
      id: 'steam:1',
      title: 'Cyberpunk 2077',
      playTime: Duration(hours: 64),
    ),
    GameActivityEntry(
      id: 'steam:2',
      title: 'Elden Ring',
      playTime: Duration(hours: 48),
    ),
    GameActivityEntry(
      id: 'games:3',
      title: 'Hades II',
      playTime: Duration(hours: 20),
    ),
    GameActivityEntry(
      id: 'emulation:4',
      title: 'RetroArch',
      playTime: Duration(hours: 12, minutes: 40),
    ),
  ],
);

/// Every probed service: healthy, warning, missing and failing ones.
const _healthReport = [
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
    status: HealthStatus.error,
    detail: HealthStateDetail(HealthState.inactive),
  ),
  HealthCheckItem(
    service: HealthService.uPower,
    status: HealthStatus.ok,
    detail: HealthNameDetail('Sysfs'),
  ),
  HealthCheckItem(
    service: HealthService.umuRun,
    status: HealthStatus.unavailable,
    detail: HealthStateDetail(HealthState.notInstalled),
  ),
  HealthCheckItem(
    service: HealthService.mako,
    status: HealthStatus.ok,
    detail: HealthStateDetail(HealthState.detected),
  ),
  HealthCheckItem(
    service: HealthService.memoryCgroup,
    status: HealthStatus.warning,
    detail: HealthStateDetail(HealthState.disabled),
  ),
  HealthCheckItem(
    service: HealthService.storage,
    status: HealthStatus.warning,
    detail: HealthFreeSpace(freeBytes: 3200000000, freePercent: 8),
  ),
];

/// Newest first, more than one screen of them.
final _logEntries = [
  for (final (index, (level, domain, message, detail)) in const [
    (LogLevel.info, 'lifecycle', 'Resumed steam:1091500', null),
    (
      LogLevel.warning,
      'network',
      'Wi-Fi scan timed out, keeping last list',
      null,
    ),
    (
      LogLevel.error,
      'audio',
      'Could not switch the audio output',
      'error: wpctl set-default 55 exited with code 1\n'
          '#0 LinuxAudioRoute.select\n'
          '#1 AudioRouteNotifier.select',
    ),
    (LogLevel.info, 'lifecycle', 'Paused steam:1091500 for the Guide', null),
    (LogLevel.info, 'input', 'Xbox Wireless Controller connected', null),
    (LogLevel.debug, 'catalog', 'Scanned 42 entries in 180 ms', null),
    (LogLevel.info, 'catalog', 'Steam library refreshed', null),
    (LogLevel.warning, 'battery', 'Charge limit is not supported', null),
    (LogLevel.info, 'lifecycle', 'Launched steam:1091500', null),
    (LogLevel.error, 'update', 'Release check failed', 'error: host not found'),
    (LogLevel.info, 'config', 'Loaded config.toml', null),
    (LogLevel.info, 'compositor', 'Connected to gamescope', null),
    (LogLevel.debug, 'input', 'Grabbed /dev/input/event12', null),
    (LogLevel.info, 'app', 'Launcher started', null),
  ].indexed)
    LogEntry(
      timestamp: _kNow.subtract(Duration(seconds: 37 * index)),
      level: level,
      domain: domain,
      message: message,
      detail: detail,
    ),
];

Settings _mockupProfile(Settings settings) =>
    settings.copyWith(user: settings.user.copyWith(name: 'Alex'));

/// What a Legion Go answers for its own levels and outputs.
const _legionValues = MachineValues(
  loaded: true,
  brightness: .75,
  volume: .65,
  audioRoutes: [
    AudioRoute(
      id: '1',
      name: '',
      isDefault: true,
      kind: AudioRouteKind.speakers,
    ),
    AudioRoute(
      id: '36',
      name: 'Legion GO',
      isDefault: false,
      kind: AudioRouteKind.speakers,
    ),
    AudioRoute(
      id: '3',
      name: '',
      isDefault: false,
      kind: AudioRouteKind.display,
    ),
  ],
  toggles: SystemToggles(
    nightMode: ToggleReady(on: false),
    microphone: ToggleReady(on: true),
    hdr: ToggleReady(on: false),
  ),
  sensors: PadSensors(touchpad: true, gyroscope: false),
  refreshRate: 144,
  screenRates: [60, 144],
  controllers: _legionControllers,
);

/// The console's own controller and a wireless one, as on the mock-ups.
const _legionControllers = DetectedControllers(
  devices: [
    InputDeviceInfo(
      eventPath: 'inputplumber:CompositeDevice0',
      name: 'Legion Go TrueStrike',
      isGamepad: true,
      origin: InputDeviceOrigin.builtin,
      virtualTarget: 'xb360',
    ),
    InputDeviceInfo(
      eventPath: '/dev/input/event12',
      name: 'DualSense Wireless',
      isGamepad: true,
    ),
  ],
  batteries: {
    '/dev/input/event12': ControllerBattery(
      name: 'DualSense Wireless',
      percent: 90,
    ),
  },
  unmatchedBatteries: [
    ControllerBattery(
      name: legionGoLeftControllerName,
      percent: 82,
      docked: true,
      side: ControllerSide.left,
    ),
    ControllerBattery(
      name: legionGoRightControllerName,
      percent: 76,
      docked: true,
      side: ControllerSide.right,
    ),
  ],
);

const _legionBluetooth = BluetoothReady(
  scanning: false,
  devices: [
    BluetoothDevice(
      address: '11:22:33:44:55:01',
      name: 'DualSense Wireless',
      paired: true,
      connected: true,
      isGamepad: true,
      batteryPercent: 90,
    ),
    BluetoothDevice(
      address: '11:22:33:44:55:02',
      name: '8BitDo Ultimate 2C',
      paired: true,
      isGamepad: true,
    ),
    BluetoothDevice(
      address: '11:22:33:44:55:03',
      name: 'Sony WH-1000XM5',
      paired: true,
      isAudio: true,
    ),
    BluetoothDevice(
      address: '11:22:33:44:55:04',
      name: 'Xbox Wireless Controller',
      isGamepad: true,
    ),
  ],
);

/// The mock-ups' covers.
final _coverDir = '${Directory.current.path}/test/fixtures/covers';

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
  await loadBundledFonts();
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

    /// More artwork files to have decoded at capture time.
    List<String> covers = const [],

    /// Settings of the home drawn, when they are not the sample's.
    Settings? homeSettings,
  }) async {
    final home = (homeSettings ?? config.settings).home;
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
            theme.at(screenUnit(Size(w, h), uiScale)).launch,
            1,
          ),
          ctx,
        );
      }
      final artworks = <String>[
        ...config.allEntries.map((entry) => entry.icon).whereType<String>(),
        ...covers,
      ];
      for (final path in artworks) {
        final file = File(path);
        if (file.existsSync()) {
          final metrics = ResponsiveMetrics.of(
            Size(w, h),
            overscanFraction: home.overscanSafeAreaFraction,
            tileAspectRatio: home.tileAspectRatio,
            cornerRadiusFraction: home.cornerRadiusFraction,
            uiScale: uiScale,
            gridColumns: home.gridColumns,
          );
          // Both the row and the open-folder grid decode at their own width:
          // warm each cache entry, or the golden catches a half-loaded tile.
          // The Guide header shows the same cover as a small thumbnail.
          final overlayStyle = theme.at(screenUnit(Size(w, h), uiScale));
          final settingsStyle = theme
              .at(screenUnit(Size(w, h), uiScale))
              .settings;
          for (final width in {
            settingsStyle.coverSmallSize.round(),
            settingsStyle.coverLargeSize.round(),
            metrics.tileSize.round(),
            metrics.gridTileWidth.round(),
            FolderTilePreview.coverWidth(
              overlayStyle.home,
              metrics.tileSize,
              metrics.tileHeight,
            ).round(),
            overlayStyle.modal.coverSize.round(),
            overlayStyle.modal.coverRowSize.round(),
            overlayStyle.modal.headerCoverSize.round(),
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

  /// A row cut at [HomeSettings.defaultRowLimit] ends on the "All software"
  /// tile: covers the row leaves out, and the count.
  Widget homeAllSoftware({bool opened = false, Settings? settings}) {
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
      settings: settings ?? config.settings,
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
        tilesPerRow:
            settings?.home.gridColumns ??
            ResponsiveMetrics.of(const Size(1920, 1080)).gridColumns,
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
  /// are named favourites in the title band.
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
    List<ControllerBattery> unmatchedBatteries = const [],
    int selectedIndex = 0,
    String language = 'en',
  }) => scoped(
    language: language,
    ControllersPage(
      fixedStatus: _barStatus,
      unmatchedBatteries: unmatchedBatteries,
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
    MachineValues machine = _legionValues,
    ActivityStats activityStats = ActivityStats.empty,
    int gamepadCount = 1,
    LibrarySummary? library,
    Map<String, Duration>? playTimes,
    List<HealthCheckItem>? health,
    Settings Function(Settings settings)? change,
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
            gamepadCount: gamepadCount,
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
            machine: machine,
            activityStats: activityStats,
          ),
          settings: (change ?? (settings) => settings)(
            config.settings.copyWith(
              sources: config.settings.sources.copyWith(
                gameFolders: gameFolders,
              ),
              uiScale: uiScale,
              enhancements: enhancements,
            ),
          ),
          browser: browser,
          connections: connections,
          wifiPage: wifiPage,
          installed: installed,
          status: _barStatus,
          library: library,
          playTimes: playTimes,
          health: health,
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
  // A living-room TV: larger interface, five portrait tiles across.
  final tv = config.settings.copyWith(
    uiScale: 1.3,
    language: 'fr',
    statusBar: const StatusBarSettings(showDate: true),
    home: config.settings.home.copyWith(tileAspectRatio: .75, gridColumns: 5),
  );
  final tvApps = [
    for (var i = 0; i < 38; i++)
      if ([..._media, ..._games][i % 7] case final app)
        CatalogApplicationAdapter(
          namespace: 'local',
          sourceId: '$i',
          title: app.title,
          artwork: Uri.file('$_artDir/${app.id}.png'),
          launchSpec: ApplicationLaunchSpec(executable: app.id),
        ),
  ];
  final tvAll = AllSoftwareFolder(
    title: const AppStrings('fr').text('All software'),
    children: tvApps,
  );
  testWidgets(
    'home on a TV at 130 % 1920x1080',
    (t) => capture(
      t,
      'home_tv_1920x1080',
      1920,
      1080,
      _homePreview(
        settings: tv,
        theme: theme,
        focus: FocusState(
          sections: [
            CatalogNodeSection(
              name: 'Tous',
              entries: withAllSoftware(tvApps, tvAll, 6),
            ),
          ],
          tileIndex: 6,
          dock: const [
            DockAction.library,
            DockAction.controllers,
            DockAction.settings,
            DockAction.bigPicture,
            DockAction.desktop,
            DockAction.power,
          ],
        ),
        assetsRoot: '/nonexistent',
        battery: const BatteryStatus(percent: 64),
        batteries: const [ControllerBattery(name: 'Xbox', percent: 82)],
        connectivity: const ConnectivityStatus(wifi: true, bluetooth: false),
      ),
      uiScale: 1.3,
      homeSettings: tv,
    ),
  );
  testWidgets(
    'grid of two rows on a TV at 130 % 1920x1080',
    (t) => capture(
      t,
      'home_grid_tv_1920x1080',
      1920,
      1080,
      homeAllSoftware(opened: true, settings: tv),
      uiScale: 1.3,
      homeSettings: tv,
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
  // --- The mock-ups' own screens (01 to 04), same data and same size ---

  CatalogApplication mockApp(
    String id,
    String title,
    String badge,
    String? subtitle,
    ApplicationLaunchSpec spec,
  ) => CatalogApplicationAdapter(
    namespace: 'local',
    sourceId: id,
    source: const CatalogSource(kind: CatalogSourceKind.flatpak),
    title: title,
    badge: badge,
    subtitle: subtitle,
    artwork: Uri.file('$_coverDir/$id.jpg'),
    launchSpec: spec,
  );
  final mockApps = [
    mockApp(
      'moonlight',
      'Moonlight',
      'Flatpak',
      'Streaming PC',
      const ApplicationLaunchSpec(
        executable: 'flatpak',
        arguments: ['run', 'com.moonlight_stream.Moonlight'],
      ),
    ),
    mockApp(
      'balatro',
      'Balatro',
      'Steam',
      'Deck Verified',
      const ApplicationLaunchSpec(executable: 'steam'),
    ),
    mockApp(
      'retroarch',
      'RetroArch',
      'Flatpak',
      'Émulation',
      const ApplicationLaunchSpec(executable: 'retroarch'),
    ),
    mockApp(
      'kodi',
      'Kodi',
      'Flatpak',
      'Média',
      const ApplicationLaunchSpec(executable: 'kodi'),
    ),
    mockApp(
      'heroic',
      'Heroic Launcher',
      'Flatpak',
      null,
      const ApplicationLaunchSpec(executable: 'heroic'),
    ),
    mockApp(
      'firefox',
      'Firefox',
      'Flatpak',
      'Navigateur',
      const ApplicationLaunchSpec(executable: 'firefox'),
    ),
  ];
  final mockCovers = [for (final app in mockApps) app.artwork!.toFilePath()];
  final mockSettings = config.settings.copyWith(
    language: 'fr',
    home: const HomeSettings(
      favoriteEntries: ['local:moonlight', 'local:balatro', 'local:retroarch'],
    ),
    statusBar: const StatusBarSettings(),
    user: const UserSettings(name: 'Thomas'),
  );
  const mockPlayTime = {
    'local:moonlight': Duration(hours: 42),
    'local:balatro': Duration(hours: 64),
    'local:retroarch': Duration(hours: 18),
    'local:kodi': Duration(hours: 11),
    'local:heroic': Duration(hours: 9),
    'local:firefox': Duration(hours: 6),
  };

  Widget mockHome({int tile = 0}) => _homePreview(
    settings: mockSettings,
    theme: theme,
    focus: FocusState(
      sections: [
        for (final name in ['Tous', 'Jeux', 'Média', 'Apps', 'Favoris'])
          CatalogNodeSection(name: name, entries: mockApps),
      ],
      tileIndex: tile,
      dock: const [
        DockAction.library,
        DockAction.controllers,
        DockAction.settings,
        DockAction.bigPicture,
        DockAction.desktop,
        DockAction.power,
      ],
    ),
    assetsRoot: '/nonexistent',
    playTime: mockPlayTime,
    machine: 'Bazzite Deck',
    battery: const BatteryStatus(percent: 64),
    batteries: const [
      ControllerBattery(name: 'Xbox', percent: 82),
      ControllerBattery(name: '8BitDo', percent: 76),
    ],
    connectivity: const ConnectivityStatus(wifi: true, bluetooth: true),
    tunnels: _tunnels,
  );

  /// [dialog] over the home, as `HomeContainer` stacks it.
  Widget overMockHome(LauncherModal? modal, Widget dialog, {int tile = 0}) =>
      Stack(
        fit: StackFit.expand,
        children: [
          mockHome(tile: tile),
          ProviderScope(
            overrides: [
              themeProvider.overrideWithValue(theme),
              settingsProvider.overrideWithValue(mockSettings),
              playTimeStoreProvider.overrideWithValue(
                MemoryPlayTimeStore(mockPlayTime),
              ),
              if (modal != null)
                modalProvider.overrideWith(() => _FixedModal(modal)),
            ],
            child: LauncherScopeHost(child: dialog),
          ),
        ],
      );

  for (final (name, w, h) in const [
    ('mockup_01_home_1280x720', 1280.0, 720.0),
    ('mockup_01_home_2560x1600', 2560.0, 1600.0),
    ('mockup_01_home_3440x1440', 3440.0, 1440.0),
  ]) {
    testWidgets(
      name,
      (t) => capture(
        t,
        name,
        w,
        h,
        mockHome(),
        covers: mockCovers,
        softShadows: true,
      ),
    );
  }
  for (final (name, modal, dialog) in [
    (
      'mockup_02_options_1280x720',
      OptionsMenuState(node: mockApps.first, canClose: false),
      const OptionsMenu(),
    ),
    (
      'mockup_02_options_details_1280x720',
      OptionsMenuState(
        node: mockApps.first,
        canClose: false,
        detailsVisible: true,
      ),
      const OptionsMenu(),
    ),
    ('mockup_03_power_1280x720', const PowerMenuState(), const PowerMenu()),
  ]) {
    testWidgets(
      name,
      (t) => capture(
        t,
        name,
        1280,
        720,
        overMockHome(modal, dialog),
        covers: mockCovers,
        softShadows: true,
      ),
    );
  }
  testWidgets(
    'mockup_04_guide_1280x720',
    (t) => capture(
      t,
      'mockup_04_guide_1280x720',
      1280,
      720,
      Stack(
        fit: StackFit.expand,
        children: [
          mockHome(),
          _OverlayHost(
            title: 'Moonlight',
            artwork: mockApps.first.artwork,
            pausedSince: _kNow.subtract(const Duration(minutes: 4)),
            settings: mockSettings,
            mockup: true,
          ),
        ],
      ),
      covers: mockCovers,
      softShadows: true,
      settle: const Duration(milliseconds: 600),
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
    bool externalScreen = false,
    bool saving = false,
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
            externalScreen: externalScreen,
            saving: saving,
          ),
        ),
      ],
    );
  }

  // The mock-ups' own states (05, 06, 07 and 30), same size and same data.
  for (final (name, menu, accent) in const [
    (
      'mockup_05_quick_controls_1280x720',
      QuickMenuState(selected: QuickRow.wireGuard),
      Color(0xFF38BDF8),
    ),
    (
      'mockup_06_quick_graphics_1280x720',
      QuickMenuState(
        tab: QuickMenuTab.graphics,
        selected: QuickRow.scalingFilter,
      ),
      Color(0xFF38BDF8),
    ),
    (
      'mockup_07_quick_performance_1280x720',
      QuickMenuState(
        tab: QuickMenuTab.performance,
        selected: QuickRow.performance,
      ),
      Color(0xFF38BDF8),
    ),
    (
      'mockup_30_quick_violet_1280x720',
      QuickMenuState(
        tab: QuickMenuTab.performance,
        selected: QuickRow.performance,
      ),
      Color(0xFFA78BFA),
    ),
  ]) {
    testWidgets(
      name,
      (t) => capture(
        t,
        name,
        1280,
        720,
        Stack(
          fit: StackFit.expand,
          children: [
            mockHome(),
            _MockupQuickMenuHost(menu: menu, accent: accent),
          ],
        ),
        covers: mockCovers,
        softShadows: true,
        settle: const Duration(milliseconds: 600),
      ),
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
    'quick menu on an external screen 2560x1600',
    (t) => capture(
      t,
      'quick_menu_external_screen_2560x1600',
      2560,
      1600,
      quickMenu(selected: QuickRow.volume, externalScreen: true),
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
    'quick menu, saving battery in a game 2560x1600',
    (t) => capture(
      t,
      'quick_menu_saving_2560x1600',
      2560,
      1600,
      quickMenu(
        tab: QuickMenuTab.performance,
        selected: QuickRow.gpuManual,
        saving: true,
      ),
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
  // Screens 12 and 13 of the mock-ups: the page inside Settings.
  Widget embeddedGameConfig(List<Override> state) => ProviderScope(
    overrides: state,
    child: settings(
      categoryIndex: gameConfigCategoryIndex,
      onContent: true,
      language: 'fr',
    ),
  );
  // Screens 14 to 16: on its own.
  Widget fullGameConfig(List<Override> state) => ProviderScope(
    overrides: state,
    child: scoped(GameConfigPage(fixedStatus: _barStatus), language: 'fr'),
  );
  bool powerMode(GameConfigItem item) =>
      item is GameConfigPerfItem && item.field == PerfField.performanceProfile;
  bool upscaler(GameConfigItem item) =>
      item is GameConfigEnhancementItem && item.option == optiscalerUpscaler;
  bool controllerType(GameConfigItem item) =>
      item is GameConfigControllerTargetItem;
  bool firstOverride(GameConfigItem item) => item is GameConfigOverrideItem;
  for (final (name, screen) in [
    (
      'game_config_global_1280x720',
      () => embeddedGameConfig(gameConfigPreview(focus: powerMode)),
    ),
    (
      'game_config_game_1280x720',
      () => embeddedGameConfig(
        gameConfigPreview(game: previewMoonlight, focus: powerMode),
      ),
    ),
    (
      'game_config_page_graphics_1280x720',
      () => fullGameConfig(
        gameConfigPreview(
          game: previewMoonlight,
          category: GameConfigCategory.graphics,
          focus: upscaler,
        ),
      ),
    ),
    (
      'game_config_page_controller_1280x720',
      () => fullGameConfig(
        gameConfigPreview(
          game: previewMoonlight,
          category: GameConfigCategory.controller,
          focus: controllerType,
        ),
      ),
    ),
    (
      'game_config_page_summary_1280x720',
      () => fullGameConfig(
        gameConfigPreview(
          game: previewMoonlight,
          category: GameConfigCategory.summary,
          focus: firstOverride,
        ),
      ),
    ),
    (
      'game_config_page_global_1280x720',
      () => fullGameConfig(gameConfigPreview()),
    ),
  ]) {
    testWidgets(
      name,
      (t) => capture(
        t,
        name,
        1280,
        720,
        screen(),
        settle: const Duration(milliseconds: 500),
      ),
    );
  }
  // The rows under the fold: everything the page can set, in one tall screen.
  for (final (name, game, category) in [
    ('performance', null, GameConfigCategory.performance),
    ('graphics', null, GameConfigCategory.graphics),
    ('graphics_game', previewMoonlight, GameConfigCategory.graphics),
    ('controller_game', previewMoonlight, GameConfigCategory.controller),
  ]) {
    testWidgets(
      'game config $name, all rows',
      (t) => capture(
        t,
        'game_config_all_${name}_1280x2600',
        1280,
        2600,
        fullGameConfig(
          gameConfigPreview(
            game: game,
            category: category,
            settings: const Settings(quickMenuComplete: true),
          ),
        ),
      ),
    );
  }
  for (final (name, missing, enhancements, focus) in [
    (
      'settings_graphics_1920x1080',
      const {'mako_flatpak': EnhancementStatus.notInstalled},
      const {'fsr4': 'on', 'mako': 'on', 'mako_output': '120'},
      (GameConfigItem item) =>
          item is GameConfigEnhancementItem && item.option == makoOutput,
    ),
    (
      'settings_graphics_missing_1920x1080',
      const {
        'fsr4': EnhancementStatus.notSetUp,
        'mako': EnhancementStatus.notInstalled,
      },
      const <String, String>{},
      (GameConfigItem item) => item is GameConfigEnhancementStatusItem,
    ),
  ]) {
    testWidgets(
      name,
      (t) => capture(
        t,
        name,
        1920,
        1080,
        embeddedGameConfig(
          gameConfigPreview(
            category: GameConfigCategory.graphics,
            focus: focus,
            missing: missing,
            global: GamePerfProfile(enhancements: enhancements),
          ),
        ),
        settle: const Duration(milliseconds: 500),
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
            ...gameConfigPreview(
              category: GameConfigCategory.graphics,
              focus: (item) =>
                  item is GameConfigEnhancementItem &&
                  item.option == makoOutput,
              global: const GamePerfProfile(enhancements: {'mako': 'on'}),
              language: 'en',
            ),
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
    for (final item in allGameConfigItems(includeResetAll: false)) {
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
        GameConfigGpuManualItem() => gameConfigItemHelp(item, const {}),
        GameConfigHdrItem() ||
        GameConfigOverrideItem() ||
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
      quickMenu(
        selected: QuickRow.cpuCores,
        advancedOpen: true,
        tab: QuickMenuTab.performance,
      ),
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
  testWidgets(
    'controllers hub fr 1280x720',
    (t) => capture(
      t,
      'controllers_hub_1280x720',
      1280,
      720,
      controllers(
        _legionControllers.devices,
        batteries: _legionControllers.batteries,
        unmatchedBatteries: _legionControllers.unmatchedBatteries,
        bluetoothState: _legionBluetooth,
        language: 'fr',
      ),
    ),
  );
  testWidgets(
    'controllers bluetooth off fr 1280x720',
    (t) => capture(
      t,
      'controllers_bluetooth_off_1280x720',
      1280,
      720,
      controllers(
        const [],
        bluetoothState: const BluetoothPoweredOff(),
        language: 'fr',
      ),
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
    'Settings profile as on the mock-up 1280x720',
    (t) => capture(
      t,
      'settings_profile_1280x720',
      1280,
      720,
      settings(
        categoryIndex: catIndex('Profile'),
        rowIndex: rowIndexOf('Profile', 'Activity statistics'),
        onContent: true,
        language: 'fr',
        system: const SystemInfo(
          machine: 'Lenovo Legion Go',
          operatingSystem: 'Bazzite Deck',
        ),
        activityStats: _activity,
        change: _mockupProfile,
      ),
    ),
  );
  testWidgets(
    'Settings appearance as on the mock-up 1280x720',
    (t) => capture(
      t,
      'settings_appearance_1280x720',
      1280,
      720,
      settings(
        categoryIndex: catIndex('Appearance'),
        rowIndex: rowIndexOf('Appearance', 'Accent colour'),
        onContent: true,
        language: 'fr',
      ),
    ),
  );
  testWidgets(
    'Settings brightness 1280x720',
    (t) => capture(
      t,
      'settings_brightness_1280x720',
      1280,
      720,
      settings(
        categoryIndex: catIndex('Appearance'),
        rowIndex: rowIndexOf('Appearance', 'Brightness'),
        onContent: true,
        language: 'fr',
      ),
    ),
  );
  testWidgets(
    'Settings custom accent 1280x720',
    (t) => capture(
      t,
      'settings_accent_custom_1280x720',
      1280,
      720,
      settings(
        categoryIndex: catIndex('Appearance'),
        rowIndex: rowIndexOf('Appearance', 'Accent colour'),
        onContent: true,
        language: 'fr',
        change: (s) => s.copyWith(accent: const Color(0xFFE60012)),
      ),
    ),
  );
  testWidgets(
    'Settings home as on the mock-up 1280x720',
    (t) => capture(
      t,
      'settings_home_1280x720',
      1280,
      720,
      settings(
        categoryIndex: catIndex('Home'),
        rowIndex: rowIndexOf('Home', 'Folder organisation'),
        onContent: true,
        language: 'fr',
        change: (s) => s.copyWith(home: s.home.copyWith(tileAspectRatio: 1)),
      ),
    ),
  );
  testWidgets(
    'Settings audio as on the mock-up 1280x720',
    (t) => capture(
      t,
      'settings_audio_1280x720',
      1280,
      720,
      settings(
        categoryIndex: catIndex('Audio'),
        rowIndex: rowIndexOf('Audio', 'Output device'),
        onContent: true,
        language: 'fr',
      ),
    ),
  );
  testWidgets(
    'Settings audio, nothing on the machine 1280x720',
    (t) => capture(
      t,
      'settings_audio_unavailable_1280x720',
      1280,
      720,
      settings(
        categoryIndex: catIndex('Audio'),
        rowIndex: rowIndexOf('Audio', 'Master volume'),
        onContent: true,
        language: 'fr',
        machine: const MachineValues(
          loaded: true,
          toggles: SystemToggles(
            nightMode: ToggleUnavailable(),
            microphone: ToggleUnavailable(),
          ),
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
  for (final (name, row) in [
    ('settings_controllers', 'Connected controllers'),
    ('settings_controllers_bottom', 'Joystick LEDs'),
  ]) {
    testWidgets(
      '$name fr 1280x720',
      (t) => capture(
        t,
        '${name}_1280x720',
        1280,
        720,
        settings(
          categoryIndex: catIndex('Controllers'),
          rowIndex: rowIndexOf('Controllers', row),
          onContent: true,
          rumbleControl: true,
          ledControl: true,
          gamepadCount: 2,
          bluetooth: _legionBluetooth,
          language: 'fr',
        ),
      ),
    );
  }
  testWidgets(
    'settings_controllers_none fr 1280x720',
    (t) => capture(
      t,
      'settings_controllers_none_1280x720',
      1280,
      720,
      settings(
        categoryIndex: catIndex('Controllers'),
        rowIndex: rowIndexOf('Controllers', 'Touchpad'),
        onContent: true,
        gamepadCount: 0,
        machine: const MachineValues(loaded: true),
        language: 'fr',
      ),
    ),
  );
  for (final (name, row) in [
    ('settings_power_display', 'Native refresh rate'),
    ('settings_power_battery', 'AC / Battery profile'),
    ('settings_power_eco', 'Eco FPS limit'),
  ]) {
    testWidgets(
      '$name fr 1280x720',
      (t) => capture(
        t,
        '${name}_1280x720',
        1280,
        720,
        settings(
          categoryIndex: catIndex('Power & display'),
          rowIndex: rowIndexOf('Power & display', row),
          onContent: true,
          screenBlanking: true,
          chargeLimit: ChargeLimit.on,
          hasBattery: true,
          language: 'fr',
          change: (s) => s.copyWith(
            energy: s.energy.copyWith(smartDock: true),
            eco: const BatteryEcoSettings(thresholdPercent: 20, fpsLimit: 40),
          ),
        ),
      ),
    );
  }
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
    'Home settings, status bar clock selected 1920x1080',
    (t) => capture(
      t,
      'settings_status_bar_1920x1080',
      1920,
      1080,
      settings(
        categoryIndex: catIndex('Home'),
        onContent: true,
        rowIndex: rowIndexOf('Home', 'Clock in the status bar'),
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
      // Editor position 2 (Emerald) over the stored cyan.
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
      uiScale: 1.5,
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
    details: WifiDetails(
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
      accessPoint: '02:00:00:7B:10:52',
    ),
  );
  for (final (name, row) in [
    ('', 1),
    ('_stays', 2),
    ('_bottom', wifiPage.items.indexOf(WifiPageItem.hardwareAddress)),
  ]) {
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
  // The mock-ups 25 to 29, with their own networks and devices.
  Widget mockConnections(int rowIndex, {WifiPage? page}) => settings(
    language: 'fr',
    categoryIndex: catIndex('Connections'),
    onContent: true,
    rowIndex: rowIndex,
    subPage: page == null
        ? null
        : WifiNetworkSubPage.fromHub(
            page.network.ssid,
            rowIndexOf('Connections', 'Network in use'),
          ),
    wifiPage: page ?? _mockWifiPage,
    radios: const ConnectivityStatus(wifi: true, bluetooth: true),
    wifi: _mockWifi,
    bluetooth: _mockBluetooth,
    wireGuard: _mockTunnels,
  );
  final folded = _mockWifiPage.items;
  for (final (name, screen) in [
    (
      '25_connections',
      mockConnections(rowIndexOf('Connections', 'Network in use')),
    ),
    (
      '26_connections_devices',
      mockConnections(rowIndexOf('Connections', 'Bluetooth device 0')),
    ),
    (
      '27_wifi_network',
      mockConnections(
        1,
        page: WifiPage(
          _mockWifiPage.network,
          details: _mockWifiPage.details,
          helpOpen: true,
        ),
      ),
    ),
    (
      '28_wifi_network_readings',
      mockConnections(
        folded.indexOf(WifiPageItem.security),
        page: _mockWifiPage,
      ),
    ),
    for (final (name, row) in [
      ('29_system', 'Language'),
      ('29_system_health', 'System health'),
      ('29_system_bottom', 'Reset launcher settings'),
    ])
      (
        name,
        settings(
          language: 'fr',
          categoryIndex: catIndex('System'),
          onContent: true,
          rowIndex: rowIndexOf('System', row),
          screenSize: const Size(2560, 1600),
          address: '192.168.1.42',
          system: const SystemInfo(
            machine: 'Lenovo Legion Go 8APU1',
            operatingSystem: 'Bazzite 41 · Handheld Deck',
            kernel: '6.12.9-204.bazzite',
            uptime: Duration(hours: 4, minutes: 12),
            diskFreeBytes: 312000000000,
            diskTotalBytes: 1000000000000,
          ),
          health: const [
            HealthCheckItem(
              service: HealthService.inputPlumber,
              status: HealthStatus.ok,
            ),
            HealthCheckItem(
              service: HealthService.networkManager,
              status: HealthStatus.warning,
            ),
          ],
          change: (settings) => settings.copyWith(language: 'fr'),
        ),
      ),
  ]) {
    testWidgets(
      'mockup $name 1280x720',
      (t) => capture(t, 'mockup_${name}_1280x720', 1280, 720, screen),
    );
  }

  /// A sub-page of Settings, in French, under a scope that freezes the clock.
  Widget settingsSubPage(
    String category,
    String row,
    SettingsSubPage Function(int returnRow) subPage, {
    int rowIndex = 0,
    ActivityStats activityStats = ActivityStats.empty,
    List<HealthCheckItem>? health,
    List<Override> overrides = const [],
  }) => ProviderScope(
    overrides: [clockProvider.overrideWithValue(() => _kNow), ...overrides],
    child: settings(
      language: 'fr',
      categoryIndex: catIndex(category),
      onContent: true,
      rowIndex: rowIndex,
      subPage: subPage(rowIndexOf(category, row)),
      activityStats: activityStats,
      health: health,
      change: (settings) => settings.copyWith(language: 'fr'),
    ),
  );

  testWidgets(
    'diagnostics journal 1920x1080',
    (t) => capture(
      t,
      'diagnostics_journal_1920x1080',
      1920,
      1080,
      settingsSubPage(
        'System',
        'Logs',
        LogViewerSubPage.new,
        overrides: [
          logViewerProvider.overrideWithBuild(
            (ref, notifier) => LogViewerState(
              load: LogLoadReady(_logEntries),
              selectedIndex: 2,
            ),
          ),
        ],
      ),
    ),
  );
  testWidgets(
    'diagnostics health 1920x1080',
    (t) => capture(
      t,
      'diagnostics_health_1920x1080',
      1920,
      1080,
      settingsSubPage(
        'System',
        'System health',
        HealthSubPage.new,
        // Storage, the last line.
        rowIndex: _healthReport.length - 1,
        health: _healthReport,
      ),
    ),
  );
  testWidgets(
    'Settings activity statistics 1920x1080',
    (t) => capture(
      t,
      'settings_statistics_1920x1080',
      1920,
      1080,
      settingsSubPage(
        'Profile',
        'Activity statistics',
        ActivityStatsSubPage.new,
        rowIndex: 2,
        activityStats: ActivityStats(
          totalPlayTime: _activity.totalPlayTime,
          playedGamesCount: _activity.playedGamesCount,
          topGames: _activity.topGames,
          recentLaunches: [
            for (final (index, ago) in const [
              Duration(hours: 2),
              Duration(days: 1),
              Duration(days: 4),
            ].indexed)
              GameActivityEntry(
                id: _activity.topGames[index].id,
                title: _activity.topGames[index].title,
                playTime: _activity.topGames[index].playTime,
                lastPlayedAt: _kNow.subtract(ago),
              ),
          ],
        ),
      ),
    ),
  );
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
        rowIndex: ApplicationField.workingFolder.index,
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

  // The mock-ups of the Library and Applications pages.
  final mockApplications = [
    for (final (id, title, badge, source, exec, args) in [
      (
        'moonlight',
        'Moonlight',
        'PC',
        'Streaming PC',
        'flatpak',
        ['run', 'com.moonlight_stream.Moonlight', '--fullscreen'],
      ),
      (
        'balatro',
        'Balatro',
        'Steam',
        'Deck Verified',
        'steam',
        ['-applaunch', '2379780'],
      ),
      (
        'retroarch',
        'RetroArch',
        'RA',
        'Émulation',
        'flatpak',
        ['run', 'org.libretro.RetroArch'],
      ),
      ('kodi', 'Kodi', 'TV', 'Média', 'flatpak', ['run', 'tv.kodi.Kodi']),
      (
        'heroic',
        'Heroic Launcher',
        'GOG',
        'Epic & GOG',
        'flatpak',
        ['run', 'com.heroicgameslauncher.hgl'],
      ),
      (
        'firefox',
        'Firefox',
        'Web',
        'Navigateur',
        'flatpak',
        ['run', 'org.mozilla.firefox'],
      ),
    ])
      MenuEntry(
        id: id,
        title: title,
        badge: badge,
        subtitle: source,
        exec: exec,
        args: args,
        icon: '$_coverDir/$id.jpg',
      ),
  ];
  Widget mockLibraryPage(
    String category, {
    int rowIndex = 1,
    SettingsSubPage? subPage,
    List<InstalledApplication>? installed,
    LibrarySummary? library,
  }) => settings(
    language: 'fr',
    categoryIndex: catIndex(category),
    onContent: true,
    rowIndex: rowIndex,
    subPage: subPage,
    applications: mockApplications,
    installed: installed,
    screenSize: const Size(1280, 720),
    gameFolders: const [
      '/home/deck/Games/PC',
      '/run/media/mmcblk0p1/SteamLibrary/PC',
    ],
    library: library,
    playTimes: const {
      'local:moonlight': Duration(hours: 42),
      'local:balatro': Duration(hours: 64),
      'local:retroarch': Duration(hours: 18),
      'local:kodi': Duration(hours: 11),
      'local:heroic': Duration(hours: 9),
      'local:firefox': Duration(hours: 6),
    },
    change: (s) => s.copyWith(
      home: s.home.copyWith(
        favoriteEntries: const [
          'local:moonlight',
          'local:balatro',
          'local:retroarch',
        ],
      ),
    ),
  );
  final mockLibrary = LibrarySummary(
    sources: {
      CatalogSourceKind.steam: [
        'Balatro',
        'Celeste',
        'Hades',
        for (var i = 3; i < 14; i++) 'Portal $i',
      ],
      CatalogSourceKind.flatpak: const [
        'Moonlight',
        'RetroArch',
        'Kodi',
        'Heroic',
        'Firefox',
        'Spotify',
      ],
      CatalogSourceKind.emulation: [for (var i = 0; i < 38; i++) '$i'],
    },
    localGames: 13,
    folderGames: const {
      '/home/deck/Games/PC': 4,
      '/run/media/mmcblk0p1/SteamLibrary/PC': 9,
    },
    scan: LibraryScanIdle(_kNow.subtract(const Duration(minutes: 2))),
  );
  for (final (name, page) in [
    (
      'mockup_17_library',
      mockLibraryPage(
        'Library',
        rowIndex: rowIndexOf('Library', 'Steam library'),
        library: mockLibrary,
      ),
    ),
    (
      'mockup_17_library_bottom',
      mockLibraryPage(
        'Library',
        rowIndex: rowIndexOf('Library', 'Global game configuration'),
        library: mockLibrary,
      ),
    ),
    ('mockup_18_applications', mockLibraryPage('Applications')),
    (
      'mockup_19_application',
      mockLibraryPage(
        'Applications',
        rowIndex: 0,
        subPage: const ApplicationSubPage('moonlight', 1),
      ),
    ),
    (
      'mockup_19_application_bottom',
      mockLibraryPage(
        'Applications',
        rowIndex: ApplicationField.remove.index,
        subPage: const ApplicationSubPage('moonlight', 1),
      ),
    ),
    (
      'mockup_20_add_application',
      mockLibraryPage(
        'Applications',
        rowIndex: 0,
        subPage: const AddApplicationSubPage(0),
        installed: [
          found(CatalogSourceKind.flatpak, 'Chiaki-ng'),
          found(CatalogSourceKind.flatpak, 'Lutris'),
          found(CatalogSourceKind.flatpak, 'Discord'),
          found(
            CatalogSourceKind.flatpak,
            'Spotify',
            status: InstalledStatus.automatic,
          ),
        ],
      ),
    ),
  ]) {
    testWidgets(
      '$name 1280x720',
      (t) => capture(
        t,
        '${name}_1280x720',
        1280,
        720,
        page,
        covers: [for (final entry in mockApplications) entry.icon!],
      ),
    );
  }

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
    this.settings = const Settings(),
    this.mockup = false,
  });

  /// With the readings of the mock-ups' status strip.
  final bool mockup;

  final LauncherModal? modal;
  final Settings settings;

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
        settingsProvider.overrideWithValue(settings),
        overlayProvider.overrideWith(_PreviewOverlay.new),
        ..._stripBatteries,
        if (mockup) ...[
          networkPortProvider.overrideWithValue(
            const _FixedNetwork(NetworkWireless(signal: 1)),
          ),
          connectivityProvider.overrideWith(
            () => _MockupConnectivity(
              const ConnectivityStatus(wifi: true, bluetooth: true),
            ),
          ),
          wireGuardFollowerProvider.overrideWith((ref) {}),
          wireGuardProvider.overrideWith(() => _MockupTunnels(_tunnels)),
        ],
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
  String? machine,
  ConnectivityStatus? connectivity,
  WireGuardState? tunnels,
}) => ProviderScope(
  overrides: [
    if (machine != null)
      systemInfoProvider.overrideWith((ref) => SystemInfo(machine: machine)),
    if (connectivity != null)
      connectivityProvider.overrideWith(
        () => _MockupConnectivity(connectivity),
      ),
    if (tunnels != null) ...[
      wireGuardFollowerProvider.overrideWith((ref) {}),
      wireGuardProvider.overrideWith(() => _MockupTunnels(tunnels)),
    ],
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
    cpuCores: CpuCoresRange(min: 2, max: 8, current: 6),
    cpuBoost: true,
    smtEnabled: true,
  );
}

class _FixedConnectivity extends ConnectivityNotifier {
  @override
  ConnectivityStatus build() =>
      const ConnectivityStatus(wifi: true, bluetooth: false);
}

class _MockupConnectivity extends ConnectivityNotifier {
  _MockupConnectivity(this._status);
  final ConnectivityStatus _status;
  @override
  ConnectivityStatus build() => _status;
}

class _MockupTunnels extends WireGuardNotifier {
  _MockupTunnels(this._state);
  final WireGuardState _state;
  @override
  WireGuardState build() => _state;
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

const _mockWifi = WifiReady([
  WifiNetwork(
    ssid: 'Livebox-Fibre-Salon',
    saved: true,
    link: ConnectionLink.connected,
    band: WifiBand.ghz5,
    bands: {WifiBand.ghz2, WifiBand.ghz5, WifiBand.ghz6},
    stays: true,
    signalPercent: 92,
  ),
  WifiNetwork(
    ssid: 'Bazzite-Mesh-6E',
    saved: true,
    signalPercent: 81,
    seenBands: {WifiBand.ghz2, WifiBand.ghz5, WifiBand.ghz6},
  ),
  WifiNetwork(
    ssid: 'iPhone de Thomas',
    saved: true,
    signalPercent: 74,
    seenBands: {WifiBand.ghz2, WifiBand.ghz5},
  ),
  WifiNetwork(
    ssid: 'Livebox-Chambre',
    signalPercent: 61,
    seenBands: {WifiBand.ghz2, WifiBand.ghz5},
  ),
  WifiNetwork(
    ssid: 'Freebox-9B24F0',
    signalPercent: 36,
    seenBands: {WifiBand.ghz2},
  ),
]);

const _mockWifiPage = WifiPage(
  WifiNetwork(
    ssid: 'Livebox-Fibre-Salon',
    saved: true,
    link: ConnectionLink.connected,
    band: WifiBand.ghz5,
    bands: {WifiBand.ghz2, WifiBand.ghz5, WifiBand.ghz6},
    stays: true,
  ),
  details: WifiDetails(
    signalPercent: 92,
    band: WifiBand.ghz5,
    frequencyMhz: 5220,
    channel: 44,
    speedMbps: 866,
    protection: WifiProtection.wpa3,
    address: '192.168.1.42',
    gateway: '192.168.1.1',
    dns: ['192.168.1.1', '1.1.1.1'],
    accessPoint: 'C4:AD:34:8F:21:9B',
    hardwareAddress: 'A8:64:F1:2C:90:1E',
  ),
);

const _mockTunnels = WireGuardReady([
  WireGuardTunnel(
    id: '1',
    name: 'maison',
    link: ConnectionLink.connected,
    address: '10.8.0.2',
  ),
  WireGuardTunnel(id: '2', name: 'bureau'),
]);

const _mockBluetooth = BluetoothReady(
  scanning: false,
  devices: [
    BluetoothDevice(
      address: 'AA:BB:CC:DD:EE:01',
      name: 'DualSense Wireless',
      paired: true,
      connected: true,
      batteryPercent: 90,
    ),
    BluetoothDevice(
      address: 'AA:BB:CC:DD:EE:02',
      name: '8BitDo Ultimate 2C',
      paired: true,
    ),
    BluetoothDevice(
      address: 'AA:BB:CC:DD:EE:03',
      name: 'Sony WH-1000XM5',
      paired: true,
      isAudio: true,
    ),
    BluetoothDevice(
      address: 'AA:BB:CC:DD:EE:04',
      name: 'Xbox Wireless Controller',
    ),
  ],
);

const _bluetooth = BluetoothReady(
  scanning: false,
  devices: [
    BluetoothDevice(
      address: 'AA:BB:CC:DD:EE:01',
      name: 'WH-1000XM5',
      paired: true,
      isAudio: true,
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
    this.externalScreen = false,
    this.saving = false,
  });

  /// A measured game, at a limit that keeps the screen at 144 Hz.
  final bool saving;

  final List<QuickPin> pins;
  final String? obstacle;
  final Map<String, String> enhancements;
  final ScalingFilter scalingFilter;
  final Color accent;
  final bool externalScreen;

  final QuickMenuState menu;
  final bool inGame;

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        themeProvider.overrideWithValue(LauncherTheme(accent: accent)),
        stringsProvider.overrideWithValue(const AppStrings('fr')),
        quickMenuStateProvider.overrideWithValue(menu),
        quickValuesReadProvider.overrideWithValue(true),
        onExternalScreenProvider.overrideWithValue(externalScreen),
        systemTogglesProvider.overrideWith(_MockupToggles.new),
        audioRoutesProvider.overrideWith(
          externalScreen ? _TvRoutes.new : _MockupRoutes.new,
        ),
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
          () => _FixedPerfMenu(
            inGame: inGame,
            scalingFilter: scalingFilter,
            fastScreen: saving,
          ),
        ),
        if (saving) ...[
          frameRatePortProvider.overrideWithValue(
            const LinuxFrameRate(path: '/nonexistent'),
          ),
          energyLogStoreProvider.overrideWithValue(
            MemoryEnergyLogStore({
              'steam:480490': GameEnergy({
                const EnergyKey(tdpWatts: 15, fpsLimit: 48): const PowerAverage(
                  minutes: 40,
                  watts: 19.2,
                  gpuPercent: 52,
                ),
              }),
            }),
          ),
        ],
        gameUsageProvider.overrideWith(() => _FixedUsage(inGame: inGame)),
        systemMonitorProvider.overrideWith(_FixedSystemMonitor.new),
      ],
      child: const LauncherScopeHost(child: QuickMenu()),
    );
  }
}

/// The quick menu with the data of its mock-up.
class _MockupQuickMenuHost extends StatelessWidget {
  const _MockupQuickMenuHost({required this.menu, required this.accent});

  final QuickMenuState menu;
  final Color accent;

  @override
  Widget build(BuildContext context) => ProviderScope(
    overrides: [
      themeProvider.overrideWithValue(LauncherTheme(accent: accent)),
      stringsProvider.overrideWithValue(const AppStrings('fr')),
      quickMenuStateProvider.overrideWithValue(menu),
      quickValuesReadProvider.overrideWithValue(true),
      quickPinsProvider.overrideWithValue(ValueList(const [])),
      quickPinObstacleProvider.overrideWith((ref, option) => null),
      missingEnhancementsProvider.overrideWith(() => _FixedMissing(const {})),
      clockProvider.overrideWithValue(() => _kNow),
      batteryPortProvider.overrideWithValue(
        const _FixedBattery(
          BatteryStatus(
            percent: 64,
            remaining: Duration(hours: 2, minutes: 10),
          ),
        ),
      ),
      quickSettingsProvider.overrideWith(_MockupQuickSettings.new),
      audioRoutesProvider.overrideWith(_MockupRoutes.new),
      connectivityProvider.overrideWith(
        () => _MockupConnectivity(
          const ConnectivityStatus(wifi: true, bluetooth: true),
        ),
      ),
      networkPortProvider.overrideWithValue(
        const _FixedNetwork(NetworkWireless(address: '10.8.0.2')),
      ),
      wireGuardProvider.overrideWith(_FixedTunnels.new),
      wireGuardFollowerProvider.overrideWithValue(null),
      padSensorsProvider.overrideWith(_FixedSensors.new),
      systemTogglesProvider.overrideWith(_MockupToggles.new),
      perfMenuProvider.overrideWith(_MockupPerfMenu.new),
      systemMonitorProvider.overrideWith(_MockupMonitor.new),
    ],
    child: const LauncherScopeHost(child: QuickMenu()),
  );
}

class _MockupQuickSettings extends QuickSettingsNotifier {
  @override
  QuickSettings build() => const QuickSettings(
    brightness: .65,
    volume: .4,
    profiles: ['low-power', 'balanced', 'performance', 'custom'],
    profile: 'balanced',
    tdp: TdpRange(min: 5, max: 30, current: 12),
    gpuClock: GpuClockRange(min: 600, max: 1600, current: 600, manual: false),
    cpuBoost: false,
    smtEnabled: true,
  );
}

class _MockupRoutes extends AudioRoutesNotifier {
  @override
  List<AudioRoute> build() => const [
    AudioRoute(
      id: '1',
      name: '',
      isDefault: true,
      kind: AudioRouteKind.speakers,
    ),
    AudioRoute(
      id: '2',
      name: 'Casque USB-C',
      isDefault: false,
      kind: AudioRouteKind.headphones,
    ),
  ];
}

/// Playing through the television, whose name is long.
class _TvRoutes extends AudioRoutesNotifier {
  @override
  List<AudioRoute> build() => const [
    AudioRoute(
      id: '1',
      name: '',
      isDefault: false,
      kind: AudioRouteKind.speakers,
    ),
    AudioRoute(
      id: '3',
      name: 'Samsung Neo QLED QN90C 55 pouces du salon',
      isDefault: true,
      kind: AudioRouteKind.display,
    ),
  ];
}

class _MockupToggles extends SystemTogglesNotifier {
  @override
  SystemToggles build() => const SystemToggles(
    nightMode: ToggleReady(on: false),
    microphone: ToggleReady(on: true),
    hdr: ToggleReady(on: false),
  );
}

class _MockupPerfMenu extends PerfMenuNotifier {
  @override
  PerfMenuState build() => const PerfMenuState(
    display: DisplayPerfState(
      fpsLimit: 60,
      refreshRate: 60,
      screenRates: [60, 144],
      scalingFilter: ScalingFilter.linear,
      sharpness: 2,
      vrs: VrsMode.off,
    ),
    overlay: PerfOverlayLevel.off,
    overlayAvailable: true,
    appId: 'local:moonlight',
    appTitle: 'Moonlight',
    hasOverride: true,
  );
}

class _MockupMonitor extends SystemMonitorNotifier {
  @override
  SystemTelemetry? build() => SystemTelemetry(
    cpuPercent: 24,
    corePercents: const [43, 32, 76, 56, 22, 50, 65, 27],
    gpuPercent: 46,
    vramUsedBytes: (2.1 * 1024 * 1024 * 1024).round(),
    vramTotalBytes: 6 * 1024 * 1024 * 1024,
    cpuTempC: 54,
    gpuTempC: 51,
    apuPowerWatts: 11.8,
  );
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
    this.fastScreen = false,
  });
  final bool fastScreen;
  final bool inGame;
  final ScalingFilter scalingFilter;

  @override
  PerfMenuState build() => PerfMenuState(
    display: DisplayPerfState(
      fpsLimit: fastScreen ? 48 : 60,
      refreshRate: fastScreen ? 144 : null,
      screenRates: fastScreen ? const [60, 144] : const [],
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
              'local:retroarch': GameEnergy({
                const EnergyKey(tdpWatts: 15): const PowerAverage(
                  minutes: 90,
                  watts: 19.2,
                  gpuPercent: 97,
                  brightnessPercent: 70,
                ),
                const EnergyKey(tdpWatts: 10, fpsLimit: 40): const PowerAverage(
                  minutes: 40,
                  watts: 13.6,
                  gpuPercent: 99,
                  brightnessPercent: 50,
                ),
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
      BatteryStatus(
        percent: 64,
        remaining: Duration(hours: 2, minutes: 10),
        fullWattHours: 49.2,
      ),
    ),
  ),
  controllerBatteryPortProvider.overrideWithValue(
    const _FixedBatteries([
      ControllerBattery(name: 'Xbox', percent: 80),
      ControllerBattery(name: '8BitDo', percent: 12, charging: true),
    ]),
  ),
];
