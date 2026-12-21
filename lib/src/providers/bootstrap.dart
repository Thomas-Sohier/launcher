// App bootstrap — sequences the async backend bring-up (§4 architecture):
//   config → [input (evdev/FFI) + Sway IPC / lifecycle] in parallel.
//
// The order matters: config must be loaded before input (which reads the Guide
// binding) and Sway (which reads the workspace/app-id settings). Once config
// is ready, input and Sway initialize concurrently to minimize boot time.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/providers/bootstrap_cancellation.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/termination_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';

/// Timeout de garde maximal pour le démarrage complet de la session kiosk.
const Duration _kBootstrapTimeout = Duration(seconds: 5);

/// Injected to make cancellation deterministic in tests and configurable by
/// the composition root without coupling the boot sequence to a clock.
final bootstrapTimeoutProvider = Provider<Duration>((_) => _kBootstrapTimeout);

/// Complété une fois que tout le backend est prêt.
/// Gère le parallélisme post-config et protège la session contre les blocages.
final bootstrapProvider = FutureProvider<void>((ref) async {
  // Future.timeout alone only stops awaiting: it does not stop sockets or the
  // evdev isolate. Abort both providers before publishing the timeout.
  final timeout = ref.read(bootstrapTimeoutProvider);
  final booting = Stopwatch()..start();
  Log.app.info('bootstrap start (timeout ${timeout.inSeconds} s)');
  final cancellation = ref.read(bootstrapCancellationProvider);
  late final Timer timeoutTimer;
  var timedOut = false;
  timeoutTimer = Timer(timeout, () {
    timedOut = true;
    cancellation.cancel();
  });
  try {
    await _bootSequence(ref).timeout(
      timeout,
      onTimeout: () {
        // The timer normally performs this one tick earlier. Keep the
        // cancellation in the timeout branch too when both callbacks race.
        if (!timedOut) {
          timedOut = true;
          cancellation.cancel();
        }
        Log.app.severe('bootstrap timed out after ${timeout.inSeconds} s');
        throw TimeoutException(
          'Bootstrap timed out after ${timeout.inSeconds}s.\n'
          'Check systemd logs, Sway IPC socket, and /dev/input permissions.',
        );
      },
    );
    Log.app.info('bootstrap done in ${booting.elapsedMilliseconds} ms');
  } finally {
    timeoutTimer.cancel();
  }
});

/// Séquence d'initialisation optimisée.
Future<void> _bootSequence(Ref ref) async {
  // Étape 1 : Chargement obligatoire de la configuration en premier
  // Configuration changes are handled by the individual services. Re-running
  // bootstrap here would unmount the router and reset navigation on each save.
  await ref.read(configProvider.future);
  Log.app.info('bootstrap: config ready');
  if (!ref.mounted) return;

  // Arrêt propre sur SIGTERM/SIGINT : rend la manette (InputPlumber) et
  // referme le Guide même si la session tue le launcher.
  ref.read(terminationHandlerProvider);

  // Étape 2 : Lancement simultané des sous-systèmes indépendants
  // L'Isolate evdev et les sockets Sway IPC s'initialisent en parallèle.
  await Future.wait([
    ref.read(inputReadyProvider.future),
    ref.read(compositorBootProvider.future),
  ]);
}
