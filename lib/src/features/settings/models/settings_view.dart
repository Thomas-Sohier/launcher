import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:launcher_bluetooth/launcher_bluetooth.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_network/launcher_network.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/energy/models/energy_forecast.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';
import 'package:switch_launcher/src/features/settings/models/machine_capabilities.dart';
import 'package:switch_launcher/src/features/settings/models/machine_values.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/features/update/models/app_update.dart';

/// What the Settings page is laid out from: which rows and applications exist.
/// The readings of [SettingsView] are left to the rows that show them.
@immutable
class SettingsStructure {
  const SettingsStructure({
    this.applications = const [],
    this.capabilities = const MachineCapabilities(),
  });

  final List<MenuEntry> applications;
  final MachineCapabilities capabilities;

  @override
  bool operator ==(Object other) =>
      other is SettingsStructure &&
      listEquals(applications, other.applications) &&
      capabilities == other.capabilities;

  @override
  int get hashCode => Object.hash(Object.hashAll(applications), capabilities);
}

@immutable
class SettingsView {
  const SettingsView({
    required this.guideBinding,
    required this.gamepadCount,
    this.windowsGames = 'Disabled',
    this.applications = const [],
    this.system = const SystemInfo(),
    this.address,
    this.screenSize,
    this.capabilities = const MachineCapabilities(),
    this.chargeLimit = ChargeLimit.unsupported,
    this.energyForecast = EnergyForecast.none,
    this.radios = ConnectivityStatus.unavailable,
    this.wifi = const WifiUnavailable(),
    this.bluetooth = const BluetoothUnavailable(),
    this.wireGuard = const WireGuardUnavailable(),
    this.appUpdate = const AppUpdateIdle(),
    this.activityStats = ActivityStats.empty,
    this.machine = const MachineValues(),
  });

  final Binding guideBinding;
  final int gamepadCount;

  /// What runs Windows executables (`Native`, `wine`, `Disabled`),
  /// untranslated.
  final String windowsGames;

  /// The applications added by hand, in config order.
  final List<MenuEntry> applications;

  /// What the About page reports about the machine; empty fields are null.
  final SystemInfo system;

  /// IPv4 address of this machine, shown by the About page.
  final String? address;

  /// Display size in physical pixels. Only the screen knows it, so the page
  /// hands it in ([withScreenSize]) instead of the port guessing.
  final Size? screenSize;

  final MachineCapabilities capabilities;

  /// Where the charge stops; `capabilities` only says whether it can.
  final ChargeLimit chargeLimit;

  /// What a power limit makes of the battery, from what games drew.
  final EnergyForecast energyForecast;

  /// The Connections category: its switches, then what its lists hold.
  final ConnectivityStatus radios;
  final WifiState wifi;
  final BluetoothState bluetooth;
  final WireGuardState wireGuard;

  /// Self-update state shown in Settings › System › Software update.
  final AppUpdateState appUpdate;

  /// Aggregated play-time and launch statistics shown under Profile.
  final ActivityStats activityStats;

  /// Levels, audio output and switches the machine keeps.
  final MachineValues machine;

  SettingsStructure get structure =>
      SettingsStructure(applications: applications, capabilities: capabilities);

  @override
  bool operator ==(Object other) =>
      other is SettingsView &&
      guideBinding == other.guideBinding &&
      gamepadCount == other.gamepadCount &&
      windowsGames == other.windowsGames &&
      listEquals(applications, other.applications) &&
      system == other.system &&
      address == other.address &&
      screenSize == other.screenSize &&
      capabilities == other.capabilities &&
      chargeLimit == other.chargeLimit &&
      energyForecast == other.energyForecast &&
      radios == other.radios &&
      wifi == other.wifi &&
      bluetooth == other.bluetooth &&
      wireGuard == other.wireGuard &&
      appUpdate == other.appUpdate &&
      activityStats == other.activityStats &&
      machine == other.machine;

  @override
  int get hashCode => Object.hash(
    guideBinding,
    gamepadCount,
    windowsGames,
    Object.hashAll(applications),
    system,
    address,
    screenSize,
    capabilities,
    chargeLimit,
    energyForecast,
    radios,
    wifi,
    bluetooth,
    wireGuard,
    appUpdate,
    activityStats,
    machine,
  );

  /// Same view, told the screen it is drawn on.
  SettingsView withScreenSize(Size? size) => SettingsView(
    guideBinding: guideBinding,
    gamepadCount: gamepadCount,
    windowsGames: windowsGames,
    applications: applications,
    system: system,
    address: address,
    screenSize: size,
    capabilities: capabilities,
    chargeLimit: chargeLimit,
    energyForecast: energyForecast,
    radios: radios,
    wifi: wifi,
    bluetooth: bluetooth,
    wireGuard: wireGuard,
    appUpdate: appUpdate,
    activityStats: activityStats,
    machine: machine,
  );
}
