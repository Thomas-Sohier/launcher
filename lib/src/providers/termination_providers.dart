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
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Watches the termination signals for the lifetime of the app. Read once by
/// the bootstrap.
final terminationHandlerProvider = Provider<void>((ref) {
  if (!Platform.isLinux) return;
  var stopping = false;
  Future<void> stop(ProcessSignal signal) async {
    if (stopping) return;
    stopping = true;
    Log.app.info('termination: $signal, shutting down');
    try {
      // Screen on and brightness back before anything that could hang.
      await ref
          .read(screenBlankerProvider)
          .dispose()
          .timeout(const Duration(seconds: 2));
    } catch (e) {
      Log.app.warning('termination: screen restore failed', e);
    }
    try {
      // The game in progress: its time is only saved every few minutes.
      await ref
          .read(playTimeProvider.notifier)
          .stop()
          .timeout(const Duration(seconds: 2));
    } catch (e) {
      Log.app.warning('termination: play time not saved', e);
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
