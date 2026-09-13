// Sway IPC + lifecycle layer, Riverpod-wrapped (§6).
//
// Boots the command/event IPC connections and the [AppController] that owns the
// launch→pause→close FSM. Fails soft: if Sway is unavailable the controller is
// null and a warning is surfaced, so the menu stays navigable (launching is
// just disabled) — the launcher runs under a supervisor that would otherwise
// restart-loop on a hard crash.

import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';

/// Résultat scellé de la tentative de connexion Sway (Dart 3 Sealed Class).
@immutable
sealed class SwayBoot {
  const SwayBoot();

  AppController? get controller => switch (this) {
        SwayBootSuccess(:final controller) => controller,
        SwayBootFailure() => null,
      };

  String? get warning => switch (this) {
        SwayBootSuccess() => null,
        SwayBootFailure(:final warning) => warning,
      };
}

class SwayBootSuccess extends SwayBoot {
  const SwayBootSuccess(this.controller);
  @override
  final AppController controller;
}

class SwayBootFailure extends SwayBoot {
  const SwayBootFailure(this.warning);
  @override
  final String warning;
}

/// Initialise l'IPC Sway et le contrôleur de cycle de vie.
final swayBootProvider = FutureProvider<SwayBoot>((ref) async {
  SwayCommandClient? cmd;
  SwayEventClient? evt;
  AppController? controller;

  try {
    // 1. Établissement des deux canaux de communication Unix Socket
    cmd = await SwayCommandClient.connect();
    evt = await SwayEventClient.subscribe(const ['window']);

    // 2. Instanciation du contrôleur de cycle de vie
    controller = AppController(
      sway: cmd,
      events: evt,
      settings: ref.read(settingsProvider),
    );

    // 3. Répercussion dynamique des réglages à chaud sans redémarrer Sway IPC
    ref.listen(settingsProvider, (_, nextSettings) {
      controller?.updateSettings(nextSettings);
    });

    // 4. Enregistrement du nettoyage final à la destruction du ProviderScope
    ref.onDispose(() => controller?.dispose());

    // 5. Récupération des conteneurs/jeux orphelins (§6.13)
    await controller.recoverOrphans();

    return SwayBootSuccess(controller);
  } catch (e, st) {
    developer.log(
      'Sway IPC connection failed. Operating in degraded fallback mode.',
      name: 'SwayBoot',
      error: e,
      stackTrace: st,
    );

    try {
      controller?.dispose();
    } catch (_) {
      cmd?.close();
      evt?.close();
    }

    return SwayBootFailure(
      'Sway IPC unavailable: $e\n'
      'Launching apps is disabled; the menu is still navigable.',
    );
  }
});

/// Fournit le contrôleur actif (ou null si Sway est absent).
final appControllerProvider = Provider<AppController?>((ref) {
  return ref.watch(
    swayBootProvider.select((async) => async.value?.controller),
  );
});

/// Avertissement unique généré lors d'un échec de connexion à Sway.
final swayWarningProvider = Provider<String?>((ref) {
  return ref.watch(
    swayBootProvider.select((async) => async.value?.warning),
  );
});
