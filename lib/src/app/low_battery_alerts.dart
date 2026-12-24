// Low battery alerts, also above a running game (`in_game_notice.dart`).
//
// The machine battery port is event driven, the controller one is asked not to
// poll while the launcher is hidden.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/in_game_notice.dart';
import 'package:switch_launcher/src/features/battery/application/low_battery_tracker.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/ui_visibility_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

export 'package:switch_launcher/src/app/in_game_notice.dart'
    show batteryAlertDurationProvider;

/// Watched once by the application shell; alerts for as long as it lives.
final lowBatteryAlertsProvider = Provider<void>((ref) {
  final tracker = LowBatteryTracker();
  final notices = ref.read(inGameNoticeProvider);

  void alert(String message, {required int percent, required bool critical}) {
    notices.show((
      message: message,
      percent: percent,
      critical: critical,
      severity: ToastSeverity.error,
      topic: null,
    ));
  }

  final machine = ref.read(batteryPortProvider).watch().listen((status) {
    final warningPercent = ref
        .read(settingsProvider)
        .energy
        .lowBatteryWarningPercent;
    final level = tracker.machine(status, warningPercent: warningPercent);
    if (level == null) return;
    final critical = level == BatteryAlertLevel.critical;
    alert(
      ref.read(stringsProvider).lowBattery(status!.percent, critical: critical),
      percent: status.percent,
      critical: critical,
    );
  }, onError: (Object e) => Log.battery.warning('battery not followed', e));

  StreamSubscription<List<ControllerBattery>>? controllers;
  void followControllers({required bool hidden}) {
    controllers?.cancel();
    controllers = ref
        .read(controllerBatteryPortProvider)
        .watch(periodic: !hidden)
        .listen(
          (batteries) {
            final warningPercent = ref
                .read(settingsProvider)
                .energy
                .lowControllerBatteryWarningPercent;
            for (final battery in tracker.controllers(
              batteries,
              warningPercent: warningPercent,
            )) {
              alert(
                ref
                    .read(stringsProvider)
                    .lowControllerBattery(battery.name, battery.percent),
                percent: battery.percent ?? 0,
                critical:
                    battery.percent != null &&
                    battery.percent! <= criticalBatteryPercent,
              );
            }
          },
          onError: (Object e) =>
              Log.battery.warning('controller batteries not followed', e),
        );
  }

  ref.listen(
    launcherUiHiddenProvider,
    (_, hidden) => followControllers(hidden: hidden),
  );
  followControllers(hidden: ref.read(launcherUiHiddenProvider));

  ref.onDispose(() {
    machine.cancel();
    controllers?.cancel();
  });
});
