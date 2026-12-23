// Low battery alerts, also above a running game.
//
// The machine battery port is event driven, the controller one is asked not to
// poll while the launcher is hidden. Outside a game the alert is a toast; over
// a game the Guide window is shown in notice mode (no focus, no input, no
// pause) for the time of the toast.

import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/features/battery/application/low_battery_tracker.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/osd_providers.dart';
import 'package:switch_launcher/src/providers/ui_visibility_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

typedef _BatteryAlert = ({String message, int percent, bool critical});

/// How long one alert keeps the notice window up: the life of a toast.
final batteryAlertDurationProvider = Provider<Duration>(
  (_) => const Duration(seconds: 4),
);

/// Watched once by the application shell; alerts for as long as it lives.
final lowBatteryAlertsProvider = Provider<void>((ref) {
  final tracker = LowBatteryTracker();
  final pending = Queue<_BatteryAlert>();
  Timer? timer;
  var disposed = false;

  void showFlutterAlert(String message, {required bool inGame}) {
    ref.read(toastProvider.notifier).error(message);
    if (inGame) {
      unawaited(ref.read(launcherViewsProvider.notifier).showNotice());
    }
  }

  void next() {
    if (pending.isEmpty) {
      timer = null;
      // No-op when a menu took the window over in the meantime.
      unawaited(ref.read(launcherViewsProvider.notifier).hideNotice());
      return;
    }
    final current = pending.removeFirst();
    final duration = ref.read(batteryAlertDurationProvider);
    final inGame =
        ref.read(applicationOnScreenProvider) &&
        ref.read(modalProvider) is! QuickMenuState;
    if (inGame) {
      final osd = ref.read(nativeOsdPortProvider);
      if (osd.isAvailable) {
        timer = Timer(duration, next);
        unawaited(
          osd
              .showBatteryAlert(
                current.message,
                percent: current.percent,
                critical: current.critical,
                duration: duration,
              )
              .then((shown) {
                if (disposed || shown || !ref.mounted) return;
                final stillInGame =
                    ref.read(applicationOnScreenProvider) &&
                    ref.read(modalProvider) is! QuickMenuState;
                showFlutterAlert(current.message, inGame: stillInGame);
              })
              .catchError((Object _) {
                if (disposed || !ref.mounted) return;
                final stillInGame =
                    ref.read(applicationOnScreenProvider) &&
                    ref.read(modalProvider) is! QuickMenuState;
                showFlutterAlert(current.message, inGame: stillInGame);
              }),
        );
        return;
      }
    }
    showFlutterAlert(current.message, inGame: inGame);
    timer = Timer(duration, next);
  }

  void alert(_BatteryAlert item) {
    pending.add(item);
    if (timer == null) next();
  }

  final machine = ref.read(batteryPortProvider).watch().listen((status) {
    final warningPercent = ref.read(settingsProvider).lowBatteryWarningPercent;
    final level = tracker.machine(status, warningPercent: warningPercent);
    if (level == null) return;
    final critical = level == BatteryAlertLevel.critical;
    alert((
      message: ref
          .read(stringsProvider)
          .lowBattery(status!.percent, critical: critical),
      percent: status.percent,
      critical: critical,
    ));
  }, onError: (Object _) {});

  StreamSubscription<List<ControllerBattery>>? controllers;
  void followControllers({required bool hidden}) {
    controllers?.cancel();
    controllers = ref
        .read(controllerBatteryPortProvider)
        .watch(periodic: !hidden)
        .listen((batteries) {
          final warningPercent = ref
              .read(settingsProvider)
              .lowControllerBatteryWarningPercent;
          for (final battery in tracker.controllers(
            batteries,
            warningPercent: warningPercent,
          )) {
            alert((
              message: ref
                  .read(stringsProvider)
                  .lowControllerBattery(battery.name, battery.percent),
              percent: battery.percent ?? 0,
              critical:
                  battery.percent != null &&
                  battery.percent! <= criticalBatteryPercent,
            ));
          }
        }, onError: (Object _) {});
  }

  ref.listen(
    launcherUiHiddenProvider,
    (_, hidden) => followControllers(hidden: hidden),
  );
  followControllers(hidden: ref.read(launcherUiHiddenProvider));

  ref.onDispose(() {
    disposed = true;
    timer?.cancel();
    machine.cancel();
    controllers?.cancel();
  });
});
