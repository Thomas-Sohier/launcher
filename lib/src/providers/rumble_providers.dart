// Controller rumble intensity, Riverpod-wrapped.
//
// The only place that selects a platform backend for [RumblePort].

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/features/rumble/application/linux_evdev_rumble.dart';
import 'package:switch_launcher/src/features/rumble/application/linux_rumble.dart';
import 'package:switch_launcher/src/features/rumble/application/rumble_port.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';

RumblePort platformRumble() {
  if (Platform.isLinux) {
    return CompositeRumble(
      primary: LinuxRumble(),
      external: LinuxEvdevRumble(),
    );
  }
  return const UnsupportedRumble();
}

/// Factory of the default backend; swapped by `test/flutter_test_config.dart`.
RumblePort Function() createRumblePort = platformRumble;

final rumblePortProvider = Provider<RumblePort>((ref) {
  final port = createRumblePort();
  ref.onDispose(() => unawaited(port.dispose()));
  return port;
});

/// Keeps the hardware controller rumble intensity in sync with
/// `rumble_intensity` and re-applies it when new controllers hotplug.
final rumbleSyncProvider = Provider<void>((ref) {
  final port = ref.watch(rumblePortProvider);
  void apply(RumbleIntensity intensity) {
    if (!port.isAvailable()) return;
    unawaited(_applyRumble(ref, port, intensity));
  }

  ref.listen(
    settingsProvider.select((s) => s.rumbleIntensity),
    (_, next) => apply(next),
    fireImmediately: true,
  );
  ref.listen(connectedGamepadsProvider, (previous, next) {
    final prevPaths = {
      for (final d in previous ?? const <InputDeviceInfo>[]) d.eventPath,
    };
    if (next.any((d) => !prevPaths.contains(d.eventPath))) {
      apply(ref.read(settingsProvider).rumbleIntensity);
    }
  });
});

Future<void> _applyRumble(
  Ref ref,
  RumblePort port,
  RumbleIntensity intensity,
) async {
  try {
    await port.setIntensity(intensity);
  } on Object catch (e) {
    Log.app.warning('rumble: update failed', e);
    if (ref.mounted) {
      final strings = ref.read(stringsProvider);
      ref
          .read(toastProvider.notifier)
          .error(strings.labelled('Could not change the setting', e));
    }
  }
}
