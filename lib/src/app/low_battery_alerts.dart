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
import 'package:switch_launcher/src/providers/ui_visibility_providers.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// How long one alert keeps the notice window up: the life of a toast.
final batteryAlertDurationProvider = Provider<Duration>(
  (_) => const Duration(seconds: 4),
);

/// Watched once by the application shell; alerts for as long as it lives.
final lowBatteryAlertsProvider = Provider<void>((ref) {
  final tracker = LowBatteryTracker();
  final pending = Queue<String>();
  Timer? timer;

  void next() {
    if (pending.isEmpty) {
      timer = null;
      // No-op when a menu took the window over in the meantime.
      unawaited(ref.read(launcherViewsProvider.notifier).hideNotice());
      return;
    }
    ref.read(toastProvider.notifier).error(pending.removeFirst());
    if (ref.read(applicationOnScreenProvider) &&
        ref.read(modalProvider) is! QuickMenuState) {
      unawaited(ref.read(launcherViewsProvider.notifier).showNotice());
    }
    timer = Timer(ref.read(batteryAlertDurationProvider), next);
  }

  void alert(String message) {
    pending.add(message);
    if (timer == null) next();
  }

  final machine = ref.read(batteryPortProvider).watch().listen((status) {
    final level = tracker.machine(status);
    if (level == null) return;
    alert(
      ref
          .read(stringsProvider)
          .lowBattery(
            status!.percent,
            critical: level == BatteryAlertLevel.critical,
          ),
    );
  }, onError: (Object _) {});

  StreamSubscription<List<ControllerBattery>>? controllers;
  void followControllers({required bool hidden}) {
    controllers?.cancel();
    controllers = ref
        .read(controllerBatteryPortProvider)
        .watch(periodic: !hidden)
        .listen((batteries) {
          for (final battery in tracker.controllers(batteries)) {
            alert(
              ref
                  .read(stringsProvider)
                  .lowControllerBattery(battery.name, battery.percent),
            );
          }
        }, onError: (Object _) {});
  }

  ref.listen(
    launcherUiHiddenProvider,
    (_, hidden) => followControllers(hidden: hidden),
  );
  followControllers(hidden: ref.read(launcherUiHiddenProvider));

  ref.onDispose(() {
    timer?.cancel();
    machine.cancel();
    controllers?.cancel();
  });
});
