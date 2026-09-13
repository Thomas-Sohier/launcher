// App bootstrap — sequences the async backend bring-up (§4 architecture):
//   config → [input (evdev/FFI) + Sway IPC / lifecycle] in parallel.
//
// The order matters: config must be loaded before input (which reads the Guide
// binding) and Sway (which reads the workspace/app-id settings). Once config
// is ready, input and Sway initialize concurrently to minimize boot time.

import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';

/// Timeout de garde maximal pour le démarrage complet de la session kiosk.
const Duration _kBootstrapTimeout = Duration(seconds: 5);

/// Complété une fois que tout le backend est prêt.
/// Gère le parallélisme post-config et protège la session contre les blocages.
final bootstrapProvider = FutureProvider<void>((ref) async {
  try {
    await _bootSequence(ref).timeout(
      _kBootstrapTimeout,
      onTimeout: () {
        throw TimeoutException(
          'Bootstrap timed out after ${_kBootstrapTimeout.inSeconds}s.\n'
          'Check systemd logs, Sway IPC socket, and /dev/input permissions.',
        );
      },
    );
  } catch (e) {
    // Fait remonter l'erreur proprement vers _DiagnosticApp dans LauncherApp
    rethrow;
  }
});

/// Séquence d'initialisation optimisée.
Future<void> _bootSequence(Ref ref) async {
  // Étape 1 : Chargement obligatoire de la configuration en premier
  // Configuration changes are handled by the individual services. Re-running
  // bootstrap here would unmount the router and reset navigation on each save.
  await ref.read(configProvider.future);
  if (!ref.mounted) return;

  // Étape 2 : Lancement simultané des sous-systèmes indépendants
  // L'Isolate evdev et les sockets Sway IPC s'initialisent en parallèle.
  await Future.wait([
    ref.watch(inputReadyProvider.future),
    ref.watch(swayBootProvider.future),
  ]);
}
