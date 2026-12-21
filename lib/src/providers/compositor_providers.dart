// Compositor + lifecycle layer, Riverpod-wrapped (§6).
//
// Selects the [CompositorPort] implementation and boots the [AppController] that owns the
// launch→pause→close FSM. Fails soft: if no compositor is available the controller is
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
import 'package:switch_launcher/src/lifecycle/unsupported_compositor.dart';
import 'package:switch_launcher/src/providers/bootstrap_cancellation.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/sway/sway_compositor.dart';
import 'package:switch_launcher/src/sway/sway_ipc.dart';

/// Résultat scellé de la tentative de connexion au compositeur (Dart 3 Sealed Class).
@immutable
sealed class CompositorBoot {
  const CompositorBoot();

  AppController? get controller => switch (this) {
    CompositorBootSuccess(:final controller) => controller,
    CompositorBootFailure() => null,
  };

  String? get warning => switch (this) {
    CompositorBootSuccess() => null,
    CompositorBootFailure(:final warning) => warning,
  };
}

class CompositorBootSuccess extends CompositorBoot {
  const CompositorBootSuccess(this.controller);
  @override
  final AppController controller;
}

class CompositorBootFailure extends CompositorBoot {
  const CompositorBootFailure(this.warning);
  @override
  final String warning;
}

/// Choisit le compositeur (seul endroit qui lit l'environnement) et démarre
/// le contrôleur de cycle de vie. Fail soft : sans compositeur supporté, le
/// contrôleur reste null.
final compositorBootProvider = FutureProvider<CompositorBoot>((ref) async {
  SwayCommandClient? cmd;
  SwayEventClient? evt;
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
    if (resolveSwaySocketPath() == null) {
      const fallback = UnsupportedCompositor('SWAYSOCK not set');
      return CompositorBootFailure(
        'Compositor unavailable: ${fallback.reason}\n'
        'Launching apps is disabled; the menu is still navigable.',
      );
    }

    // 1. Établissement des deux canaux de communication Unix Socket
    cmd = await SwayCommandClient.connect();
    evt = await SwayEventClient.subscribe(const ['window']);

    // 2. Instanciation du contrôleur de cycle de vie
    controller = AppController(
      compositor: SwayCompositor(
        ipc: IpcSwayPort(commands: cmd, events: evt),
        layout: () => _swayLayout(ref.read(settingsProvider)),
      ),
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

    return CompositorBootSuccess(controller);
  } catch (e, st) {
    developer.log(
      'Compositor connection failed. Operating in degraded fallback mode.',
      name: 'CompositorBoot',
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

    return CompositorBootFailure(
      'Compositor unavailable: $e\n'
      'Launching apps is disabled; the menu is still navigable.',
    );
  }
});

SwayLayout _swayLayout(Settings settings) => SwayLayout(
  launcherWorkspace: settings.launcherWorkspace,
  appWorkspace: settings.appWorkspace,
  launcherAppId: settings.launcherAppId,
);

LifecycleOptions _lifecycleOptions(Settings settings) => LifecycleOptions(
  launchTimeout: settings.launchTimeout,
  closeTimeout: settings.closeTimeout,
);

/// Fournit le contrôleur actif (ou null sans compositeur).
final appControllerProvider = Provider<AppController?>((ref) {
  return ref.watch(
    compositorBootProvider.select((async) => async.value?.controller),
  );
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

/// Avertissement unique généré lors d'un échec de connexion au compositeur.
final compositorWarningProvider = Provider<String?>((ref) {
  return ref.watch(
    compositorBootProvider.select((async) => async.value?.warning),
  );
});
