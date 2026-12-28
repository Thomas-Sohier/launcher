// Joystick ring LEDs, Riverpod-wrapped.
//
// The only place that selects a platform backend for [LedPort].

import 'dart:async';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:switch_launcher/src/app/battery_eco_controller.dart';
import 'package:switch_launcher/src/features/battery/models/battery_eco_state.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

/// Warning red used while discharging at or below `energy.lowBatteryWarningPercent`.
const _ledLowBatteryColor = LedColor(red: 255, green: 32, blue: 32);

/// Eco green used while Battery Eco Max mode is actively capping performance.
const _ledEcoColor = LedColor(red: 48, green: 220, blue: 100);

/// Charging green used while the machine battery is actively charging.
const _ledChargingColor = LedColor(red: 64, green: 230, blue: 120);

/// Resolves the target joystick ring LED color (`null` means LEDs off).
LedColor? resolveLedColor({
  required LedMode mode,
  required Color accent,
  BatteryStatus? battery,
  BatteryEcoState ecoState = const BatteryEcoInactive(),
  int lowBatteryWarningPercent = 0,
}) {
  if (mode == LedMode.off) return null;
  if (battery != null && battery.isLowAt(lowBatteryWarningPercent)) {
    return _ledLowBatteryColor;
  }
  if (ecoState is BatteryEcoActive) {
    return _ledEcoColor;
  }
  if (battery != null && battery.charging) {
    return _ledChargingColor;
  }
  return switch (mode) {
    LedMode.off => null,
    LedMode.white => LedColor.white,
    LedMode.accent => LedColor(
      red: (accent.r * 255).round(),
      green: (accent.g * 255).round(),
      blue: (accent.b * 255).round(),
    ),
  };
}

LedPort platformLed() {
  if (Platform.isLinux) return LinuxLed();
  return const UnsupportedLed();
}

/// Factory of the default backend; swapped by `test/flutter_test_config.dart`.
LedPort Function() createLedPort = platformLed;

final ledPortProvider = Provider<LedPort>((ref) {
  final port = createLedPort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

final ledSupportedProvider = FutureProvider.autoDispose<bool>((ref) {
  // Une manette branchée peut apporter ses LED : on redemande.
  ref.watch(gamepadCountProvider);
  return ref.watch(ledPortProvider).isSupported();
});

/// Keeps the hardware joystick ring LEDs in sync with `led_mode`, `accent`,
/// battery status, and Eco Max mode.
final ledSyncProvider = Provider<void>((ref) {
  final port = ref.watch(ledPortProvider);
  Timer? retryTimer;
  var generation = 0;

  void scheduleRetry(LedColor? color, int attempt, int gen) {
    const delays = [
      Duration(seconds: 3),
      Duration(seconds: 5),
      Duration(seconds: 10),
    ];
    if (attempt >= delays.length) return;
    retryTimer?.cancel();
    retryTimer = Timer(delays[attempt], () {
      if (!ref.mounted || gen != generation) return;
      unawaited(
        _applyLed(
          ref,
          port,
          color,
          onTransientFailure: () => scheduleRetry(color, attempt + 1, gen),
        ),
      );
    });
  }

  void sync() {
    retryTimer?.cancel();
    final gen = ++generation;
    final s = ref.read(settingsProvider);
    final color = resolveLedColor(
      mode: s.ledMode,
      accent: s.accent,
      battery: ref.read(batteryStatusProvider),
      ecoState: ref.read(batteryEcoStateProvider),
      lowBatteryWarningPercent: s.energy.lowBatteryWarningPercent,
    );
    unawaited(() async {
      if (!await port.isSupported() || !ref.mounted || gen != generation) {
        return;
      }
      await _applyLed(
        ref,
        port,
        color,
        onTransientFailure: () => scheduleRetry(color, 0, gen),
      );
    }());
  }

  ref.onDispose(() {
    generation++;
    retryTimer?.cancel();
  });
  ref.listen(
    settingsProvider.select(
      (s) => (
        mode: s.ledMode,
        accent: s.accent,
        lowBatteryWarningPercent: s.energy.lowBatteryWarningPercent,
      ),
    ),
    (_, _) => sync(),
  );
  ref.listen(batteryStatusProvider, (_, _) => sync());
  ref.listen(batteryEcoStateProvider, (_, _) => sync());
  sync();
});

Future<void> _applyLed(
  Ref ref,
  LedPort port,
  LedColor? color, {
  void Function()? onTransientFailure,
}) async {
  try {
    if (color == null) {
      await port.setOff();
    } else {
      await port.setColor(color);
    }
  } on LedException catch (e) {
    if (e.deviceUnavailable) {
      Log.app.info('led: device unavailable during update (will retry)', e);
      onTransientFailure?.call();
      return;
    }
    Log.app.warning('led: update failed', e);
    if (ref.mounted) {
      final strings = ref.read(stringsProvider);
      ref
          .read(toastProvider.notifier)
          .error(strings.labelled('Could not change the setting', e));
    }
  } on Object catch (e) {
    Log.app.warning('led: update failed', e);
    if (ref.mounted) {
      final strings = ref.read(stringsProvider);
      ref
          .read(toastProvider.notifier)
          .error(strings.labelled('Could not change the setting', e));
    }
  }
}
