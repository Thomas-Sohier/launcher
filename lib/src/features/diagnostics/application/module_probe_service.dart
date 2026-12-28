// Probes optional executables and D-Bus services without throwing, so
// Diagnostics › System health can report exact capability availability.

import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/features/diagnostics/models/module_status.dart';

/// Checks availability of optional host binaries and D-Bus services.
class ModuleProbeService {
  const ModuleProbeService({
    required ProgramProbe programs,
    required DBusHub dbus,
  }) : _programs = programs,
       _dbus = dbus;

  static const List<String> probedBinaries = [
    'wpctl',
    'pw-dump',
    'nmcli',
    'rfkill',
    'grim',
    'systemctl',
    'udisksctl',
    'mako-launch',
    'umu-run',
  ];

  static const List<String> probedDbusServices = [
    'org.freedesktop.NetworkManager',
    'org.bluez',
    'org.freedesktop.UPower',
    'org.shadowblip.InputPlumber',
    'com.steampowered.SteamOSManager1',
  ];

  final ProgramProbe _programs;
  final DBusHub _dbus;

  /// Probes all configured binaries and D-Bus services. Never throws.
  Future<List<ModuleStatus>> probeAll() async {
    final checks = <Future<ModuleStatus>>[
      for (final binary in probedBinaries) _probeBinary(binary),
      for (final service in probedDbusServices) _probeDbus(service),
    ];
    final results = await Future.wait(checks);
    return List<ModuleStatus>.unmodifiable(results);
  }

  Future<ModuleStatus> _probeBinary(String binary) async {
    final bool found;
    try {
      found = await _programs.has(binary);
    } on Object {
      return ModuleStatus(
        id: 'bin:$binary',
        name: binary,
        availability: ModuleUnavailable(MissingBinary(binary)),
      );
    }
    return ModuleStatus(
      id: 'bin:$binary',
      name: binary,
      availability: found
          ? const ModuleAvailable()
          : ModuleUnavailable(MissingBinary(binary)),
    );
  }

  Future<ModuleStatus> _probeDbus(String service) async {
    final bool available;
    try {
      available = await _dbus.hasService(service);
    } on Object {
      return ModuleStatus(
        id: 'dbus:$service',
        name: service,
        availability: ModuleUnavailable(MissingDbusService(service)),
      );
    }
    return ModuleStatus(
      id: 'dbus:$service',
      name: service,
      availability: available
          ? const ModuleAvailable()
          : ModuleUnavailable(MissingDbusService(service)),
    );
  }
}
