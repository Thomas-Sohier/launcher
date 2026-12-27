import 'package:flutter/foundation.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/features/games/models/file_panel.dart';
import 'package:switch_launcher/src/features/network/models/network_status.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';

/// The page frozen in one state, for previews: nothing below it reads a
/// provider.
typedef SettingsPreview = ({
  SettingsNavState nav,
  SettingsView view,
  Settings settings,
  FilePanel? browser,
  List<ConnectionEntry>? connections,
  WifiPage? wifiPage,
  List<InstalledApplication>? installed,
  SettingsBarStatus status,
  LibrarySummary? library,
  Map<String, Duration>? playTimes,
  List<HealthCheckItem>? health,
});

/// The readings at the right of the top bar.
@immutable
class SettingsBarStatus {
  const SettingsBarStatus({
    this.tunnel,
    this.network = const NetworkUnknown(),
    this.battery,
    this.clockFormat = ClockFormat.h24,
    this.now = DateTime.now,
  });

  /// Name of the WireGuard tunnel in use.
  final String? tunnel;
  final NetworkStatus network;
  final BatteryStatus? battery;
  final ClockFormat clockFormat;
  final DateTime Function() now;
}
