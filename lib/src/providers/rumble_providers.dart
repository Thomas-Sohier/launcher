// Controller rumble intensity, Riverpod-wrapped.
//
// The only place that selects a platform backend for [RumblePort].

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/features/rumble/application/linux_evdev_rumble.dart';
import 'package:switch_launcher/src/features/rumble/application/linux_rumble.dart';
import 'package:switch_launcher/src/features/rumble/application/rumble_port.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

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
/// `rumble_intensity`.
final rumbleSyncProvider = Provider<void>((ref) {
  final port = ref.watch(rumblePortProvider);
  if (!port.isAvailable()) return;
  ref.listen(settingsProvider.select((s) => s.rumbleIntensity), (_, next) {
    unawaited(_applyRumble(port, next));
  }, fireImmediately: true);
});

Future<void> _applyRumble(RumblePort port, RumbleIntensity intensity) async {
  try {
    await port.setIntensity(intensity);
  } on Object catch (e) {
    Log.app.warning('rumble: update failed', e);
  }
}
