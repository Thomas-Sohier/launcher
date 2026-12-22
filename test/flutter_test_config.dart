// Runs around every test file (flutter_test convention).

import 'dart:async';

import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/features/battery/application/battery_port.dart';
import 'package:switch_launcher/src/features/battery/application/charge_limit_port.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_battery_port.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/desktop_mode_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/idle/application/screen_idle_port.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/features/network/application/network_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/system/application/system_info_port.dart';
import 'package:switch_launcher/src/providers/app_source_providers.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/connectivity_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/desktop_mode_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/pad_sensors_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';

import 'support/no_unix_sockets.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Never reach afunix.sys on Windows: it bugchecks the whole machine.
  installUnixSocketGuard();
  // No test watches the developer's disk for config edits.
  ConfigLoader.watchDirectory = (_) => const Stream.empty();
  // Launches recorded by a test stay in its own container, never in the
  // developer's ~/.local/state.
  LaunchHistoryStore.createDefault = MemoryLaunchHistoryStore.new;
  PlayTimeStore.createDefault = MemoryPlayTimeStore.new;
  // The status bar never reads the developer's network or controllers.
  createBatteryPort = () => const UnsupportedBattery();
  createChargeLimitPort = () => const UnsupportedChargeLimit();
  createNetworkPort = () => const UnsupportedNetwork();
  createControllerBatteryPort = () => const UnsupportedControllerBattery();
  // ...nor reads its `/proc` or runs `df` for the About page.
  createSystemInfoPort = () => const UnsupportedSystemInfo();
  // ...nor lists the Steam games, Flatpaks and .desktop entries installed
  // on the developer's machine.
  createAppSourcePorts = unsupportedAppSources;
  // The quick menu never opens a D-Bus connection from a test.
  createQuickSettingsPort = () => const UnsupportedQuickSettings();
  // ...nor runs nmcli or rfkill.
  createConnectivityPort = () => const UnsupportedConnectivity();
  // ...nor filters the developer's controller, nor reads their choice.
  createPadSensorsPort = ({required inputPlumber}) =>
      const UnsupportedPadSensors();
  PadSensorsStore.createDefault = MemoryPadSensorsStore.new;
  // ...nor opens an X11 session or writes the mangoapp file.
  createDisplayPerfPort = () => const UnsupportedDisplayPerf();
  createPerfOverlayPort = () => const UnsupportedPerfOverlay();
  // ...nor reads the developer's perf_profiles.json.
  PerfProfileStore.createDefault = MemoryPerfProfileStore.new;
  // ...nor looks for mako-launch, nor writes its profile.
  createEnhancementPorts = (_) => [
    for (final system in kEnhancements) UnsupportedEnhancement(system),
  ];
  // ...nor holds an idle inhibition on the session bus.
  createScreenIdlePort = () => const UnsupportedScreenIdle();
  // ...nor switches their screens off.
  createScreenPowerPort = () => const UnsupportedScreenPower();
  // ...nor asks steamos-manager whether a desktop session exists.
  createDesktopModePort = () => const UnsupportedDesktopMode();
  await testMain();
}
