// Runs around every test file (flutter_test convention).

import 'dart:async';

import 'package:launcher_audio/launcher_audio.dart';
import 'package:launcher_bluetooth/launcher_bluetooth.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/audio/application/audio_route_volume_store.dart';
import 'package:switch_launcher/src/features/big_picture/application/big_picture_port.dart';
import 'package:switch_launcher/src/features/catalog/application/launch_history.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/controllers/application/controller_profile_store.dart';
import 'package:switch_launcher/src/features/desktop_mode/application/desktop_mode_port.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_reader_port.dart';
import 'package:switch_launcher/src/features/diagnostics/application/rescue_port.dart';
import 'package:switch_launcher/src/features/diagnostics/application/system_health_port.dart';
import 'package:switch_launcher/src/features/display_perf/application/display_perf_port.dart';
import 'package:switch_launcher/src/features/dock/application/external_display_port.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/application/frame_rate_port.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_port.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement_catalog.dart';
import 'package:switch_launcher/src/features/game_resolution/game_resolution_port.dart';
import 'package:switch_launcher/src/features/games/application/exe_runner_resolver.dart';
import 'package:switch_launcher/src/features/idle/application/screen_idle_port.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_store.dart';
import 'package:switch_launcher/src/features/perf_overlay/application/perf_overlay_port.dart';
import 'package:switch_launcher/src/features/perf_profiles/application/perf_profile_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_levels_store.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/screenshot/application/screenshot_port.dart';
import 'package:switch_launcher/src/features/system/application/linux_mount_watcher.dart';
import 'package:switch_launcher/src/features/system/application/mount_watcher_port.dart';
import 'package:switch_launcher/src/features/system/application/system_info_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/update/application/app_update_port.dart';
import 'package:switch_launcher/src/features/update/application/update_check_store.dart';
import 'package:switch_launcher/src/providers/app_source_providers.dart';
import 'package:switch_launcher/src/providers/audio_route_providers.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/big_picture_providers.dart';
import 'package:switch_launcher/src/providers/bluetooth_providers.dart';
import 'package:switch_launcher/src/providers/connectivity_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/desktop_mode_providers.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/providers/dock_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/epp_providers.dart';
import 'package:switch_launcher/src/providers/fan_control_providers.dart';
import 'package:switch_launcher/src/providers/frame_rate_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/game_resolution_providers.dart';
import 'package:switch_launcher/src/providers/hardware_tuning_providers.dart';
import 'package:switch_launcher/src/providers/led_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/pad_sensors_providers.dart';
import 'package:switch_launcher/src/providers/panel_saving_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';
import 'package:switch_launcher/src/providers/rumble_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/screenshot_providers.dart';
import 'package:switch_launcher/src/providers/system_monitor_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/providers/system_toggles_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';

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
  EnergyLogStore.createDefault = MemoryEnergyLogStore.new;
  GameMetadataStore.createDefault = MemoryGameMetadataStore.new;
  // The status bar never reads the developer's network or controllers.
  createBatteryPort = () => const UnsupportedBattery();
  createChargeLimitPort = () => const UnsupportedChargeLimit();
  createPanelSavingPort = () => const UnsupportedPanelSaving();
  createBluetoothPort = () => const UnsupportedBluetooth();
  createNetworkPort = () => const UnsupportedNetwork();
  createWifiPort = () => const UnsupportedWifi();
  createWifiRecoveryPort = () => const UnsupportedWifiRecovery();
  createWireGuardPort = () => const UnsupportedWireGuard();
  // ...nor opens a page on the developer's network.
  createPhoneImportPort = (_) => const UnsupportedPhoneImport();
  createControllerBatteryPort = () => const UnsupportedControllerBattery();
  // ...nor reads its `/proc` or runs `df` for the About page.
  createSystemInfoPort = () => const UnsupportedSystemInfo();
  // ...nor polls `/proc/stat`, `drm` or `hwmon` for the Performance tab.
  createSystemMonitorPort = () => const UnsupportedSystemMonitor();
  // ...nor lists the Steam games, Flatpaks and .desktop entries installed
  // on the developer's machine.
  createAppSourcePorts = unsupportedAppSources;
  createAutomaticIconEnvironment = () => null;
  // The quick menu never opens a D-Bus connection from a test.
  createQuickSettingsPort = () => const UnsupportedQuickSettings();
  QuickLevelsStore.createDefault = MemoryQuickLevelsStore.new;
  // ...nor runs nmcli or rfkill.
  createConnectivityPort = () => const UnsupportedConnectivity();
  // ...nor filters the developer's controller, nor reads their choice.
  createPadSensorsPort = ({required inputPlumber}) =>
      const UnsupportedPadSensors();
  PadSensorsStore.createDefault = MemoryPadSensorsStore.new;
  // ...nor opens an X11 session or writes the mangoapp file.
  createDisplayPerfPort = () => const UnsupportedDisplayPerf();
  createPerfOverlayPort = () => const UnsupportedPerfOverlay();
  // ...nor resizes the display of the games.
  createGameResolutionPort = () => const UnsupportedGameResolution();
  // ...nor reads the frame rate pipe of gamescope.
  createFrameRatePort = () => const UnsupportedFrameRate();
  // ...nor reads the developer's perf_profiles.json.
  PerfProfileStore.createDefault = MemoryPerfProfileStore.new;
  // ...nor reads the developer's controller_profiles.json.
  ControllerProfileStore.createDefault = MemoryControllerProfileStore.new;
  // ...nor looks for mako-launch, nor writes its profile.
  createEnhancementPorts = (_) => [
    for (final system in kEnhancements) UnsupportedEnhancement(system),
  ];
  // ...nor probes host PATH for umu-run / wine.
  resolvePlatformExeRunner = (configured) async {
    final trimmed = configured.trim();
    return trimmed.isEmpty ? const NoExeRunner() : ManualExeRunner(trimmed);
  };
  // ...nor holds an idle inhibition on the session bus.
  createScreenIdlePort = () => const UnsupportedScreenIdle();
  // ...nor switches their screens off.
  createScreenPowerPort = () => const UnsupportedScreenPower();
  // ...nor asks steamos-manager whether a desktop session exists.
  createDesktopModePort = () => const UnsupportedDesktopMode();
  // ...nor looks for their Steam account.
  createBigPicturePort = () => const UnsupportedBigPicture();
  // ...nor drives joystick ring LEDs.
  createLedPort = () => const UnsupportedLed();
  // ...nor watches DRM connectors for external displays.
  createExternalDisplayPort = () => const UnsupportedExternalDisplay();
  // ...nor adjusts controller rumble intensity.
  createRumblePort = () => const UnsupportedRumble();
  // ...nor reads or writes CPU EPP preference.
  createEppPort = () => const UnsupportedEpp();
  // ...nor reads or writes CPU max freq, APU power limits or GPU clock range.
  createCpuFreqPort = () => const UnsupportedCpuFreq();
  createApuPowerPort = () => const UnsupportedApuPower();
  createGpuClockRangePort = () => const UnsupportedGpuClockRange();
  // ...nor reads or writes sysfs fan controls.
  createFanControlPort = () => const UnsupportedFanControl();
  // ...nor invokes wpctl to list/switch audio outputs.
  createAudioRoutePort = () => const UnsupportedAudioRoute();
  AudioRouteVolumeStore.createDefault = MemoryAudioRouteVolumeStore.new;
  // ...nor mutes the microphone or writes gamescope's colour atoms.
  createSystemTogglesPort = (_) => const UnsupportedSystemToggles();
  // ...nor captures screenshots with grim.
  createScreenshotPort = () => const UnsupportedScreenshot();
  // ...nor probes the developer's install dir or contacts GitHub.
  createAppUpdatePort = () => const UnsupportedAppUpdate();
  UpdateCheckStore.createDefault = MemoryUpdateCheckStore.new;
  // ...nor reads host logs, inspects host services or runs rescue commands.
  createLogReaderPort = () => const UnsupportedLogReader();
  createSystemHealthPort = ({required inputPlumberAvailable}) =>
      const UnsupportedSystemHealth();
  createModuleProbe = ({required dbus}) => null;
  createRescuePort = ({required onResetController, required configDir}) =>
      const UnsupportedRescue();
  // ...nor watches host mount directories or enumerates block devices.
  createMountWatcherPort = () => const UnsupportedMountWatcher();
  LinuxMountWatcher.watchDirectory = (_) => const Stream.empty();
  createStoragePort = () => const UnsupportedStorage();
  await testMain();
}
