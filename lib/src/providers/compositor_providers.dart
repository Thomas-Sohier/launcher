// Compositor + lifecycle layer, Riverpod-wrapped (§6).
//
// Selects the [CompositorConnector] and boots the [AppController] that owns the
// launch→pause→close FSM. Fails soft: if no compositor is available the controller is
// null and a warning is surfaced, so the menu stays navigable (launching is
// just disabled) — the launcher runs under a supervisor that would otherwise
// restart-loop on a hard crash.

import 'dart:async';
import 'dart:io' as io;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_daemon_client/launcher_daemon_client.dart';
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/cpu_affinity/cpu_affinity_strategy.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_session.dart';
import 'package:switch_launcher/src/gamescope/gamescope_connector.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/daemon_lifecycle_controller.dart';
import 'package:switch_launcher/src/lifecycle/file_paused_session_store.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/linux/linux_process.dart';
import 'package:switch_launcher/src/lifecycle/linux/steam_launch_options.dart';
import 'package:switch_launcher/src/lifecycle/linux/systemd_scopes.dart';
import 'package:switch_launcher/src/providers/bootstrap_cancellation.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/logging/log.dart';
import 'package:switch_launcher/src/sway/sway_compositor.dart';
import 'package:switch_launcher/src/sway/sway_connector.dart';

/// Résultat scellé de la tentative de connexion au compositeur (Dart 3 Sealed Class).
@immutable
sealed class CompositorBoot {
  const CompositorBoot();

  LifecycleControllerPort? get controller => switch (this) {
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
  final LifecycleControllerPort controller;
}

class CompositorBootFailure extends CompositorBoot {
  const CompositorBootFailure(this.warning);
  @override
  final String warning;
}

/// Environnement de la session (surchargeable en test).
final compositorEnvironmentProvider = Provider<Map<String, String>>(
  (_) => io.Platform.environment,
);

/// Fabrique de client IPC vers `switch-launcherd` (surchargeable en test pour
/// éviter tout vrai socket Unix).
typedef DaemonClientFactory = Future<DaemonClient> Function(String socketPath);

/// Chemin explicite du socket `switch-launcherd` (`SWITCH_LAUNCHER_DAEMON_SOCK`).
/// Retourne `null` si absent : le comportement par défaut reste sur
/// [AppController] intégré.
final daemonSocketPathProvider = Provider<String?>((ref) {
  final environment = ref.watch(compositorEnvironmentProvider);
  final path = environment[kDaemonSocketEnvVar];
  if (path == null || path.isEmpty) return null;
  return path;
});

/// Client IPC par défaut adossé au socket Unix `AF_UNIX`.
final daemonClientFactoryProvider = Provider<DaemonClientFactory>(
  (_) =>
      (socketPath) async => DaemonClient(
        connector: () => UnixSocketDaemonTransport.connect(socketPath),
      ),
);

/// Ouverture d'une session X11 (faux injectable en test).
final x11SessionOpenerProvider = Provider<X11SessionOpener>(
  (_) => LinuxX11Session.open,
);

/// Seul endroit qui choisit le compositeur. Gamescope est prioritaire ; sinon
/// Sway, dont le connecteur échoue proprement s'il est absent.
final compositorConnectorProvider = Provider<CompositorConnector>((ref) {
  final environment = ref.watch(compositorEnvironmentProvider);
  if (isGamescopeSession(environment)) {
    return GamescopeConnector(
      environment: environment,
      openSession: ref.watch(x11SessionOpenerProvider),
      launcherPid: io.pid,
    );
  }
  return SwayConnector(
    environment: environment,
    layout: () => _swayLayout(ref.read(settingsProvider)),
  );
});

/// Lancement et contrôle des applications. Le cycle de vie n'existe que sous
/// Linux ; ailleurs, aucun compositeur ne se connecte et rien n'est lancé.
final processPortProvider = Provider<ProcessPort>((ref) {
  final port = LinuxProcess(
    environment: ref.watch(compositorEnvironmentProvider),
    scopes: const SystemdScopes(),
    steamOptions: SteamLaunchOptions.forEnvironment(
      ref.watch(compositorEnvironmentProvider),
    ),
    closeSteamAfterGame: () => ref.read(settingsProvider).closeSteamAfterGame,
  );
  ref.onDispose(port.dispose);
  // Read at each launch: resolve the game's unified config once, apply
  // enhancements, and wrap the command/env with CPU affinity when requested.
  return EnhancedProcess(port, (application) async {
    var prepared = await ref
        .read(enhancementSessionProvider)
        .prepare(application);
    final profiles = await ref.read(perfProfilesProvider.future);
    final config = profiles.resolveConfigForGame(application.id);
    if (config.displayScalePercent case final percent?
        when percent >= 100 && percent <= 250) {
      final factor = percent / 100.0;
      final gdkScale = factor.round().clamp(1, 3);
      final gdkDpiScale = factor / gdkScale;
      final spec = prepared.launchSpec;
      prepared = _AffinityPrepared(
        prepared,
        spec.copyWith(
          environment: {
            ...spec.environment,
            'QT_SCALE_FACTOR': factor.toStringAsFixed(2),
            'QT_AUTO_SCREEN_SCALE_FACTOR': '0',
            'GDK_SCALE': '$gdkScale',
            'GDK_DPI_SCALE': gdkDpiScale.toStringAsFixed(3),
          },
        ),
      );
      Log.process.info(
        'display scale for "${application.id}": $percent % '
        '(QT_SCALE_FACTOR=${factor.toStringAsFixed(2)}, '
        'GDK_SCALE=$gdkScale, GDK_DPI_SCALE=${gdkDpiScale.toStringAsFixed(3)})',
      );
    }
    final cores = config.cpuAffinityCores;
    if (cores == null || cores <= 0) return prepared;
    final topology = await ref.read(cpuTopologyProvider.future);
    final cpuIds = topology.logicalCpusFor(
      physicalCores: cores,
      smtEnabled: config.smtEnabled ?? true,
    );
    if (cpuIds.isEmpty) return prepared;
    final strategy = selectCpuAffinityStrategy(
      prepared.launchSpec,
      exeRunner: ref.read(settingsProvider).exeRunner,
    );
    final nextSpec = strategy.apply(prepared.launchSpec, cpuIds);
    if (nextSpec == prepared.launchSpec) return prepared;
    Log.process.info(
      'cpu affinity for "${application.id}": '
      'cores=$cores smt=${config.smtEnabled ?? true} cpus=${cpuIds.join(',')}',
    );
    return _AffinityPrepared(prepared, nextSpec);
  }, onStoreIssue: (issue) => ref.read(enhancementSessionProvider).leftOut(issue));
});

final pausedSessionStoreProvider = Provider<PausedSessionStore>(
  (ref) => FilePausedSessionStore.forEnvironment(
    ref.watch(compositorEnvironmentProvider),
  ),
);

/// Se connecte au compositeur et démarre le contrôleur de cycle de vie. Fail
/// soft : sans compositeur joignable, le contrôleur reste null.
final compositorBootProvider = FutureProvider<CompositorBoot>((ref) async {
  CompositorPort? compositor;
  LifecycleControllerPort? controller;

  // The provider owns the compositor for the whole attempt, including failures
  // before AppController exists. Both disposal and bootstrap cancellation are
  // abort hooks.
  Future<void>? closing;
  Future<void> close() => closing ??= () async {
    try {
      await (controller?.dispose() ?? compositor?.close());
    } catch (e) {
      Log.app.warning('compositor: close failed', e);
    }
  }();

  ref.onDispose(() => unawaited(close()));
  ref.read(bootstrapCancellationProvider).register(close);

  final daemonSocketPath = ref.read(daemonSocketPathProvider);
  if (daemonSocketPath != null && !io.Platform.isWindows) {
    DaemonClient? pendingClient;
    DaemonLifecycleController? daemonController;
    try {
      pendingClient = await ref.read(daemonClientFactoryProvider)(
        daemonSocketPath,
      );
      if (closing != null) {
        await pendingClient.dispose();
        pendingClient = null;
        throw const CompositorException('connection cancelled');
      }
      daemonController = DaemonLifecycleController(client: pendingClient);
      pendingClient = null;
      controller = daemonController;
      await daemonController.connect();
      if (closing != null) {
        throw const CompositorException('connection cancelled');
      }
      daemonController.updateOptions(
        _lifecycleOptions(ref.read(settingsProvider)),
      );
      ref.listen(
        settingsProvider,
        (_, next) => daemonController!.updateOptions(_lifecycleOptions(next)),
      );
      unawaited(daemonController.presentLauncher());
      Log.app.info('daemon boot done ($daemonSocketPath)');
      return CompositorBootSuccess(daemonController);
    } catch (e) {
      if (closing != null) {
        await (daemonController?.dispose() ?? pendingClient?.dispose());
        controller = null;
        return const CompositorBootFailure(
          'Compositor unavailable: connection cancelled\n'
          'Launching apps is disabled; the menu is still navigable.',
        );
      }
      Log.app.warning(
        'daemon unavailable at $daemonSocketPath, falling back to local '
        'compositor',
        e,
      );
      await (daemonController?.dispose() ?? pendingClient?.dispose());
      controller = null;
    }
  }

  try {
    final connected = await ref.read(compositorConnectorProvider).connect();
    if (closing != null) {
      // Aborted while connecting: close() had nothing to release yet.
      await connected.close();
      throw const CompositorException('connection cancelled');
    }
    compositor = connected;
    final started = controller = AppController(
      compositor: connected,
      process: ref.read(processPortProvider),
      pausedStore: ref.read(pausedSessionStoreProvider),
      options: _lifecycleOptions(ref.read(settingsProvider)),
      inputIsolation: ref.read(inputServiceProvider),
      guideWindow: ref.read(guideWindowPortProvider),
    );
    ref.listen(
      settingsProvider,
      (_, next) => started.updateOptions(_lifecycleOptions(next)),
    );
    await started.recoverOrphans();
    // Gamescope n'affiche rien tant qu'aucun client ne le demande : le
    // launcher se présente lui-même dès que sa fenêtre existe.
    unawaited(started.presentLauncher());
    Log.app.info('compositor boot done');
    return CompositorBootSuccess(started);
  } catch (e, st) {
    final reason = e is CompositorException ? e.message : '$e';
    Log.app.severe('compositor unavailable, launching disabled', e, st);
    await close();
    return CompositorBootFailure(
      'Compositor unavailable: $reason\n'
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
final appControllerProvider = Provider<LifecycleControllerPort?>((ref) {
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

/// Vrai tant qu'une application occupe l'écran : ce qui n'alimente que
/// l'interface du launcher peut s'arrêter.
final applicationOnScreenProvider = Provider<bool>(
  (ref) => ref.watch(
    lifecycleSnapshotProvider.select(
      (snapshot) => snapshot.value?.applicationOnScreen ?? false,
    ),
  ),
);

/// Vrai tant que le compositeur montre l'application, même figée sous le menu
/// Guide : la fenêtre du launcher est alors cachée.
final applicationInFrontProvider = Provider<bool>(
  (ref) => ref.watch(
    lifecycleSnapshotProvider.select(
      (snapshot) => snapshot.value?.applicationInFront ?? false,
    ),
  ),
);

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

class _AffinityPrepared implements CatalogApplication {
  const _AffinityPrepared(this._application, this.launchSpec);

  final CatalogApplication _application;

  @override
  final ApplicationLaunchSpec launchSpec;
  @override
  String get id => _application.id;
  @override
  String get title => _application.title;
  @override
  String? get subtitle => _application.subtitle;
  @override
  String? get badge => _application.badge;
  @override
  Uri? get artwork => _application.artwork;
  @override
  CatalogSource get source => _application.source;
}
