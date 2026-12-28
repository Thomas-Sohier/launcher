// The screen of an idle launcher (see features/idle): keeping it awake on a
// desktop, blanking it in the dedicated game session. The only place that
// knows which idle backends exist.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:switch_launcher/src/features/idle/application/linux_screen_idle.dart';
import 'package:switch_launcher/src/features/idle/application/linux_screen_power.dart';
import 'package:switch_launcher/src/features/idle/application/screen_arbiter.dart';
import 'package:switch_launcher/src/features/idle/application/screen_blanker.dart';
import 'package:switch_launcher/src/features/idle/application/screen_idle_port.dart';
import 'package:switch_launcher/src/features/idle/application/screen_power_port.dart';
import 'package:switch_launcher/src/features/power/models/power_action.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/dbus_providers.dart';
import 'package:switch_launcher/src/providers/power_providers.dart';
import 'package:switch_launcher/src/providers/quick_settings_providers.dart';

ScreenIdlePort platformScreenIdle({DBusHub? hub}) {
  if (Platform.isLinux) return LinuxScreenIdle(hub: hub);
  return const UnsupportedScreenIdle();
}

/// Factory of the default backend. `test/flutter_test_config.dart` swaps it so
/// no test opens the session bus.
ScreenIdlePort Function() createScreenIdlePort = platformScreenIdle;

final screenIdlePortProvider = Provider<ScreenIdlePort>((ref) {
  final port = identical(createScreenIdlePort, platformScreenIdle)
      ? platformScreenIdle(hub: ref.watch(dbusHubProvider))
      : createScreenIdlePort();
  ref.onDispose(port.dispose);
  return port;
});

ScreenPowerPort platformScreenPower({DBusHub? hub}) {
  if (Platform.isLinux && isDedicatedGamescopeSession(Platform.environment)) {
    return LinuxScreenPower(hub: hub);
  }
  return const UnsupportedScreenPower();
}

/// Default factory, swapped by `test/flutter_test_config.dart`.
ScreenPowerPort Function() createScreenPowerPort = platformScreenPower;

/// Disposed by [screenArbiterProvider], which switches the screens on first.
final screenPowerPortProvider = Provider<ScreenPowerPort>(
  (ref) => identical(createScreenPowerPort, platformScreenPower)
      ? platformScreenPower(hub: ref.watch(dbusHubProvider))
      : createScreenPowerPort(),
);

/// What idle blanking and Smart Dock go through to switch screens.
final screenArbiterProvider = Provider<ScreenArbiter>((ref) {
  final arbiter = ScreenArbiter(ref.watch(screenPowerPortProvider));
  ref.onDispose(arbiter.close);
  return arbiter;
});

/// Monotonic clock of the blanking delay; null: the process stopwatch.
final idleClockProvider = Provider<Duration Function()?>((_) => null);

/// Nothing plays on the screen nor is about to: the home, with or without a
/// session retained behind it, or the Guide menu over a frozen game. A game
/// the menu leaves running (realtime stream) keeps the screen on.
bool _atHome(LifecycleSnapshot? snapshot) => switch (snapshot) {
  null || NoSession() => true,
  PendingLaunch() => false,
  FollowedSession(:final launching, :final state, :final guideState) =>
    !launching &&
        (state.isTerminal ||
            guideState == GuideSessionState.retained ||
            (guideState == GuideSessionState.open &&
                state == LifecycleState.paused)),
};

final screenBlankerProvider = Provider<ScreenBlanker>((ref) {
  final quick = ref.watch(quickSettingsPortProvider);
  final screens = ref.watch(screenArbiterProvider);
  final power = ref.watch(powerPortProvider);
  final blanker = ScreenBlanker(
    screens: screens,
    readBrightness: quick.readBrightness,
    writeBrightness: quick.setBrightness,
    onSleep: () => power.execute(PowerAction.sleep),
    isOnBattery: () => ref.read(batteryStatusProvider)?.pluggedIn == false,
    monotonic: ref.watch(idleClockProvider),
  );
  ref.onDispose(blanker.dispose);
  // Elsewhere the blanker stays inert: nothing to follow.
  if (!screens.isSupported) return blanker;
  ref.listen(
    lifecycleSnapshotProvider.select((s) => _atHome(s.value)),
    (_, atHome) => blanker.setAtHome(atHome: atHome),
    fireImmediately: true,
  );
  ref.listen(settingsProvider.select((s) => s.energy.screenOffMinutes), (
    _,
    minutes,
  ) {
    blanker.setDelay(minutes == 0 ? null : Duration(minutes: minutes));
  }, fireImmediately: true);
  ref.listen(settingsProvider.select((s) => s.energy.autoSleepMinutes), (
    _,
    minutes,
  ) {
    blanker.setSleepDelay(minutes == 0 ? null : Duration(minutes: minutes));
  }, fireImmediately: true);
  ref.listen(batteryStatusProvider.select((b) => b?.pluggedIn), (_, pluggedIn) {
    if (pluggedIn == false) blanker.unplugged();
  });
  return blanker;
});
