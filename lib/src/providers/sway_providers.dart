// Sway IPC + lifecycle layer, Riverpod-wrapped (§6).
//
// Boots the command/event IPC connections and the [AppController] that owns the
// launch→pause→close FSM. Fails soft: if Sway is unavailable the controller is
// null and a warning is surfaced, so the menu stays navigable (launching is
// just disabled) — the launcher runs under a supervisor that would otherwise
// restart-loop on a hard crash.

import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/bootstrap_cancellation.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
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
  IpcSwayPort? port;
  AppController? controller;

  // The provider owns both sockets for the whole attempt, including failures
  // before AppController exists. Both disposal and bootstrap cancellation are
  // abort hooks.
  Future<void> closeResources() async {
    try {
      if (controller != null) {
        await controller.dispose();
      } else {
        await evt?.close();
        await cmd?.close();
      }
    } catch (_) {}
  }

  ref.onDispose(() => unawaited(closeResources()));
  ref.read(bootstrapCancellationProvider).register(closeResources);

  try {
    // 1. Établissement des deux canaux de communication Unix Socket
    cmd = await SwayCommandClient.connect();
    evt = await SwayEventClient.subscribe(const ['window']);

    // 2. Instanciation du contrôleur de cycle de vie
    port = IpcSwayPort(commands: cmd, events: evt);
    controller = AppController(
      sway: port,
      options: _lifecycleOptions(ref.read(settingsProvider)),
      inputIsolation: ref.read(inputServiceProvider),
      guideWindow: ref.read(guideWindowPortProvider),
    );

    // 3. Répercussion dynamique des seuls réglages du cycle de vie.
    ref.listen(settingsProvider, (_, nextSettings) {
      controller?.updateOptions(_lifecycleOptions(nextSettings));
    });

    // 4. Le hook de propriété ci-dessus ferme aussi les sockets en cas
    // d'échec de souscription ou d'annulation pendant le démarrage.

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
      if (controller != null) {
        await controller.dispose();
      } else {
        await evt?.close();
        await cmd?.close();
      }
    } catch (_) {}

    return SwayBootFailure(
      'Sway IPC unavailable: $e\n'
      'Launching apps is disabled; the menu is still navigable.',
    );
  }
});

LifecycleOptions _lifecycleOptions(Settings settings) => LifecycleOptions(
  launcherWorkspace: settings.launcherWorkspace,
  appWorkspace: settings.appWorkspace,
  launcherAppId: settings.launcherAppId,
  launchTimeout: settings.launchTimeout,
  closeTimeout: settings.closeTimeout,
);

/// Fournit le contrôleur actif (ou null si Sway est absent).
final appControllerProvider = Provider<AppController?>((ref) {
  return ref.watch(swayBootProvider.select((async) => async.value?.controller));
});

/// Snapshot réactif : l'instance mutable reste confinée au contrôleur.
final lifecycleSnapshotProvider = StreamProvider<LifecycleSnapshot?>((ref) {
  final controller = ref.watch(appControllerProvider);
  if (controller == null) return Stream.value(null);
  return Stream.multi((events) {
    events.add(controller.snapshot);
    final subscription = controller.onState.listen(
      (_) => events.add(controller.snapshot),
      onError: events.addError,
      onDone: events.close,
    );
    events.onCancel = subscription.cancel;
  });
});

/// Application kept alive at the launcher by the Guide menu (Home), or null.
/// The home row shows it as its first tile while the session is retained.
final retainedSessionProvider = Provider<CatalogApplication?>((ref) {
  final retained = ref.watch(
    lifecycleSnapshotProvider.select(
      (snapshot) => snapshot.value?.guideState == GuideSessionState.retained,
    ),
  );
  if (!retained) return null;
  return ref.read(appControllerProvider)?.active?.entry;
});

/// Avertissement unique généré lors d'un échec de connexion à Sway.
final swayWarningProvider = Provider<String?>((ref) {
  return ref.watch(swayBootProvider.select((async) => async.value?.warning));
});
