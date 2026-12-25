// Orderly shutdown on SIGTERM / SIGINT / SIGHUP (end of the gamescope
// session, `kill`, systemd stop). systemd sends SIGTERM *and* SIGHUP when it
// stops a login session scope (Bazzite sets KillUserProcesses=true): an
// unhandled SIGHUP killed the launcher before the SIGTERM handler could run.
//
// Without it the Dart VM dies with the process and nothing is restored: on the
// Legion Go, InputPlumber stayed in intercept mode 2 after a `kill`, so the
// controller kept feeding a launcher that no longer existed. The handler hides
// the Guide, releases the input isolation through the lifecycle controller,
// restores the input backend (InputPlumber's initial intercept mode), then
// exits. Linux only: Windows has no SIGTERM to watch.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/idle/application/screen_arbiter.dart';
import 'package:switch_launcher/src/features/idle/application/screen_blanker.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Screens on and brightness back, without waiting longer than [timeout]. The
/// screens do not wait for the brightness.
Future<void> releaseScreens(
  ScreenBlanker blanker,
  ScreenArbiter screens, {
  Duration timeout = const Duration(seconds: 2),
}) async {
  try {
    await Future.wait([blanker.dispose(), screens.close()]).timeout(timeout);
  } catch (e) {
    Log.app.warning('termination: screen restore failed', e);
  }
}

/// Watches the termination signals for the lifetime of the app. Read once by
/// the bootstrap.
final terminationHandlerProvider = Provider<void>((ref) {
  if (!Platform.isLinux) return;
  var stopping = false;
  Future<void> stop(ProcessSignal signal) async {
    if (stopping) return;
    stopping = true;
    Log.app.info('termination: $signal, shutting down');
    // Before anything that could hang.
    await releaseScreens(
      ref.read(screenBlankerProvider),
      ref.read(screenArbiterProvider),
    );
    try {
      // The game in progress: its time and power draw are only saved every few
      // minutes.
      await Future.wait([
        ref.read(playTimeProvider.notifier).stop(),
        ref.read(energyLogProvider.notifier).stop(),
      ]).timeout(const Duration(seconds: 2));
    } catch (e) {
      Log.app.warning('termination: play time or power draw not saved', e);
    }
    try {
      final controller = ref.read(compositorBootProvider).value?.controller;
      await controller?.dispose().timeout(const Duration(seconds: 3));
    } catch (e) {
      Log.app.warning('termination: controller dispose failed', e);
    }
    try {
      await ref
          .read(inputServiceProvider)
          .dispose()
          .timeout(const Duration(seconds: 2));
    } catch (e) {
      Log.app.warning('termination: input dispose failed', e);
    }
    Log.app.info('termination: exit');
    exit(0);
  }

  final subscriptions = [
    ProcessSignal.sigterm.watch().listen(stop),
    ProcessSignal.sigint.watch().listen(stop),
    ProcessSignal.sighup.watch().listen(stop),
  ];
  ref.onDispose(() {
    for (final subscription in subscriptions) {
      unawaited(subscription.cancel());
    }
  });
});
