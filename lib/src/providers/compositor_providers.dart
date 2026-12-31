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
import 'package:launcher_gamescope/launcher_gamescope.dart';
import 'package:launcher_hardware/launcher_hardware.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/app/guide_window.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/cpu_affinity/cpu_affinity_strategy.dart';
import 'package:switch_launcher/src/features/enhancements/application/enhancement_session.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/gamescope/gamescope_connector.dart';
import 'package:switch_launcher/src/gamescope/gamescope_session.dart';
import 'package:switch_launcher/src/gamescope/shared_x11_session.dart';
import 'package:switch_launcher/src/lifecycle/app_controller.dart';
import 'package:switch_launcher/src/lifecycle/file_paused_session_store.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_controller_port.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/lifecycle/linux/linux_process.dart';
import 'package:switch_launcher/src/lifecycle/linux/steam_launch_options.dart';
import 'package:switch_launcher/src/lifecycle/linux/systemd_scopes.dart';
import 'package:switch_launcher/src/providers/bootstrap_cancellation.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/providers/game_library_providers.dart';
import 'package:switch_launcher/src/providers/game_resolution_providers.dart';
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

  CompositorPort? get compositor => switch (this) {
    CompositorBootSuccess(:final compositor) => compositor,
    CompositorBootFailure() => null,
  };

  String? get warning => switch (this) {
    CompositorBootSuccess() => null,
    CompositorBootFailure(:final warning) => warning,
  };

  List<CompositorWarning> get warnings => switch (this) {
    CompositorBootSuccess(:final warnings) => warnings,
    CompositorBootFailure() => const [],
  };
}

class CompositorBootSuccess extends CompositorBoot {
  const CompositorBootSuccess(
    this.controller, {
    this.compositor,
    this.warnings = const [],
  });

  @override
  final LifecycleControllerPort controller;

  @override
  final CompositorPort? compositor;

  @override
  final List<CompositorWarning> warnings;
}

/// Échec de connexion au compositeur.
///
/// [warning] conserve le message complet pour compatibilité ; [reasonKey] porte
/// la clé traduisible (`AppStrings`) et [detail] le détail technique brut.
class CompositorBootFailure extends CompositorBoot {
  const CompositorBootFailure(
    this.warning, {
    this.reasonKey = defaultReasonKey,
    this.detail,
  });

  static const defaultReasonKey =
      'Compositor unavailable; launching apps is disabled';

  @override
  final String warning;

  /// Clé anglaise traduisible via `AppStrings`.
  final String reasonKey;

  /// Détail technique brut (ex. message de [CompositorException]).
  final String? detail;
}

/// Environnement de la session (surchargeable en test).
final compositorEnvironmentProvider = Provider<Map<String, String>>(
  (_) => io.Platform.environment,
);

/// Ouverture d'une session X11 (faux injectable en test).
final x11SessionOpenerProvider = Provider<X11SessionOpener>(
  (_) => LinuxX11Session.open,
);

/// Shared lazy root-window X11 session (`watchEvents: false`) for gamescope
/// display performance settings and system toggles, avoiding duplicate worker
/// isolates.
final gamescopeRootX11Provider = Provider<SharedX11Session?>((ref) {
  final environment = ref.watch(compositorEnvironmentProvider);
  if (!io.Platform.isLinux || !isGamescopeSession(environment)) {
    return null;
  }
  final session = SharedX11Session(
    () => LinuxX11Session.open(watchEvents: false),
  );
  ref.onDispose(() => unawaited(_closeSharedX11(session)));
  return session;
});

Future<void> _closeSharedX11(SharedX11Session session) async {
  try {
    await session.close();
  } on Object catch (e) {
    Log.app.warning('gamescope root X11 session close failed', e);
  }
}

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
    closeSteamAfterGame: () =>
        ref.read(settingsProvider).sources.closeSteamAfterGame,
  );
  ref.onDispose(port.dispose);
  // Read at each launch: resolve the game's unified config once, apply
  // enhancements, and wrap the command/env with CPU affinity when requested.
  return EnhancedProcess(
    port,
    (application) async {
      final profiles = await ref.read(perfProfilesProvider.future);
      final config = profiles.resolveConfigForGame(application.id);
      await ref
          .read(gameResolutionSessionProvider)
          .begin(
            application.launchSpec.steamAppId == null
                ? null
                : config.renderScalePercent,
          );
      return applyLaunchConfig(
        application,
        prepareEnhancements: ref.read(enhancementSessionProvider).prepare,
        config: config,
        readCpuTopology: () => ref.read(cpuTopologyProvider.future),
        exeRunner: ref.read(effectiveExeRunnerProvider),
        forceX11ForGamescope: isGamescopeSession(
          ref.read(compositorEnvironmentProvider),
        ),
      );
    },
    onStoreIssue: (issue) =>
        ref.read(enhancementSessionProvider).leftOut(issue),
  );
});

/// Builds environment variables to cap reported VRAM for DXVK/VKD3D-Proton
/// (`DXVK_CONFIG`) and Mesa/RADV (`override_vram_size`).
///
/// Returns an empty map when [limitMb] is `<= 0`. When [existingDxvkConfig] is
/// non-empty, strips any previous `dxgi.maxDeviceMemory` /
/// `dxgi.maxSharedMemory` directives while preserving all other directives.
@visibleForTesting
Map<String, String> buildVramLimitEnv(
  int limitMb, {
  String? existingDxvkConfig,
}) {
  if (limitMb <= 0) return const {};
  final sharedMb = (limitMb ~/ 2).clamp(512, 2048);
  final kept = <String>[];
  if (existingDxvkConfig != null && existingDxvkConfig.trim().isNotEmpty) {
    for (final rawEntry in existingDxvkConfig.split(RegExp(r'[;\n]'))) {
      final entry = rawEntry.trim();
      if (entry.isEmpty) continue;
      final eq = entry.indexOf('=');
      if (eq > 0) {
        final key = entry.substring(0, eq).trim();
        if (key == 'dxgi.maxDeviceMemory' || key == 'dxgi.maxSharedMemory') {
          continue;
        }
      }
      kept.add(entry);
    }
  }
  kept.add('dxgi.maxDeviceMemory=$limitMb');
  kept.add('dxgi.maxSharedMemory=$sharedMb');
  return {'DXVK_CONFIG': kept.join(';'), 'override_vram_size': '$limitMb'};
}

/// Inserts Flatpak `--env=KEY=VALUE` flags immediately after `flatpak run`,
/// whether `flatpak` is the top-level executable or wrapped by an enhancement
/// wrapper (such as `mako-launch flatpak run ...`).
List<String> _injectFlatpakRunEnvArgs(
  ApplicationLaunchSpec spec,
  List<String> envArgs,
) {
  if (p.basename(spec.executable) == 'flatpak' &&
      spec.arguments.isNotEmpty &&
      spec.arguments.first == 'run') {
    return ['run', ...envArgs, ...spec.arguments.skip(1)];
  }
  for (var i = 0; i < spec.arguments.length - 1; i++) {
    if (p.basename(spec.arguments[i]) == 'flatpak' &&
        spec.arguments[i + 1] == 'run') {
      return [
        ...spec.arguments.take(i + 2),
        ...envArgs,
        ...spec.arguments.skip(i + 2),
      ];
    }
  }
  return spec.arguments;
}

/// Default environment variables forcing Xwayland under a gamescope session,
/// where window tracking (`_NET_WM_PID`, `STEAM_GAME`, `BASELAYER`) is X11-only,
/// and routing GTK/Qt input methods through IBus so text-field focus triggers
/// the launcher's virtual keyboard.
const _gamescopeX11Env = <String, String>{
  'WAYLAND_DISPLAY': '',
  'GDK_BACKEND': 'x11',
  'QT_QPA_PLATFORM': 'xcb',
  'SDL_VIDEODRIVER': 'x11',
  'ELECTRON_OZONE_PLATFORM_HINT': 'x11',
  'GTK_IM_MODULE': 'ibus',
  'QT_IM_MODULE': 'ibus',
};

/// Prepares [application] with enhancements, VRAM limit env vars, per-game
/// launch overrides (custom environment variables and custom runner), display
/// scale env vars, and CPU affinity. CPU affinity strategy is chosen from the
/// **original** `application.launchSpec` before enhancement wrappers (such as
/// `mako-launch`) replace the executable.
@visibleForTesting
Future<CatalogApplication> applyLaunchConfig(
  CatalogApplication application, {
  required Future<CatalogApplication> Function(CatalogApplication)
  prepareEnhancements,
  required GamePerfProfile config,
  required Future<CpuTopology> Function() readCpuTopology,
  required String exeRunner,
  bool Function(String command)? commandExists,
  bool forceX11ForGamescope = false,
}) async {
  // The Steam client is no game: what is set here would reach every game it
  // starts.
  if (application.launchSpec.steamClient) return application;
  var prepared = await prepareEnhancements(application);
  final validCustomEnv = {
    for (final MapEntry(:key, :value) in config.customEnv.entries)
      if (isValidEnvKey(key)) key: value,
  };
  final vramEnv = switch (config.vramLimitMb) {
    final limitMb? when limitMb > 0 => buildVramLimitEnv(
      limitMb,
      existingDxvkConfig: prepared.launchSpec.environment['DXVK_CONFIG'],
    ),
    _ => const <String, String>{},
  };
  final gamescopeEnv = forceX11ForGamescope
      ? _gamescopeX11Env
      : const <String, String>{};
  final mergedEnv = {...gamescopeEnv, ...vramEnv, ...validCustomEnv};
  if (mergedEnv.isNotEmpty) {
    final spec = prepared.launchSpec;
    final flatpakExtraArgs = <String>[
      if (forceX11ForGamescope &&
          !spec.arguments.contains('--nosocket=wayland') &&
          !spec.arguments.contains('--socket=wayland'))
        '--nosocket=wayland',
      if (forceX11ForGamescope)
        for (final entry in _gamescopeX11Env.entries)
          if (entry.key != 'WAYLAND_DISPLAY' &&
              !validCustomEnv.containsKey(entry.key))
            '--env=${entry.key}=${entry.value}',
      for (final key in vramEnv.keys) '--env=$key=${mergedEnv[key]}',
    ];
    final nextArgs = flatpakExtraArgs.isEmpty
        ? spec.arguments
        : _injectFlatpakRunEnvArgs(spec, flatpakExtraArgs);
    prepared = prepared.withLaunchSpec(
      spec.copyWith(
        environment: {
          ...gamescopeEnv,
          ...spec.environment,
          ...vramEnv,
          ...validCustomEnv,
        },
        arguments: nextArgs,
      ),
    );
    if (vramEnv.isNotEmpty) {
      Log.process.info(
        'vram limit for "${application.id}": ${config.vramLimitMb} MB',
      );
    }
    if (validCustomEnv.isNotEmpty) {
      Log.process.info(
        'custom env for "${application.id}": '
        '${validCustomEnv.keys.join(', ')}',
      );
    }
  }
  final runner = config.customRunner?.trim();
  if (runner != null && runner.isNotEmpty) {
    final exists = commandExists != null
        ? commandExists(runner)
        : p.isAbsolute(runner)
        ? await io.File(runner).exists()
        : await ProgramProbe().has(runner);
    if (exists) {
      final spec = prepared.launchSpec;
      prepared = prepared.withLaunchSpec(
        spec.copyWith(
          executable: runner,
          arguments: [spec.executable, ...spec.arguments],
        ),
      );
      Log.process.info('custom runner for "${application.id}": $runner');
    } else {
      Log.process.warning(
        'custom runner "$runner" for "${application.id}" not found; '
        'falling back to default command',
      );
    }
  }
  if (config.displayScalePercent case final percent?
      when percent >= 100 && percent <= 250) {
    final factor = percent / 100.0;
    final gdkScale = factor.round().clamp(1, 3);
    final gdkDpiScale = factor / gdkScale;
    final spec = prepared.launchSpec;
    prepared = prepared.withLaunchSpec(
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
  final topology = await readCpuTopology();
  final cpuIds = topology.logicalCpusFor(
    physicalCores: cores,
    smtEnabled: config.smtEnabled ?? true,
  );
  if (cpuIds.isEmpty) return prepared;
  final strategy = await selectCpuAffinityStrategyAsync(
    application.launchSpec,
    exeRunner: exeRunner,
    commandExists: commandExists,
  );
  final nextSpec = strategy.apply(prepared.launchSpec, cpuIds);
  if (nextSpec == prepared.launchSpec) return prepared;
  Log.process.info(
    'cpu affinity for "${application.id}": '
    'cores=$cores smt=${config.smtEnabled ?? true} cpus=${cpuIds.join(',')}',
  );
  return prepared.withLaunchSpec(nextSpec);
}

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

  try {
    final connector = ref.read(compositorConnectorProvider);
    final CompositorPort connected;
    final List<CompositorWarning> warnings;
    if (connector is DiagnosticCompositorConnector) {
      final result = await connector.connectWithWarnings();
      connected = result.compositor;
      warnings = result.warnings;
    } else {
      connected = await connector.connect();
      warnings = const [];
    }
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
    return CompositorBootSuccess(
      started,
      compositor: connected,
      warnings: warnings,
    );
  } catch (e, st) {
    final reason = e is CompositorException ? e.message : '$e';
    Log.app.severe('compositor unavailable, launching disabled', e, st);
    await close();
    return CompositorBootFailure(
      'Compositor unavailable: $reason\n'
      'Launching apps is disabled; the menu is still navigable.',
      detail: reason,
    );
  }
});

SwayLayout _swayLayout(Settings settings) => SwayLayout(
  launcherWorkspace: settings.session.launcherWorkspace,
  appWorkspace: settings.session.appWorkspace,
  launcherAppId: settings.session.launcherAppId,
);

LifecycleOptions _lifecycleOptions(Settings settings) => LifecycleOptions(
  launchTimeout: settings.session.launchTimeout,
  closeTimeout: settings.session.closeTimeout,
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
      (snapshot) => switch (snapshot.value) {
        FollowedSession(:final guideState) =>
          guideState == GuideSessionState.retained,
        null || NoSession() || PendingLaunch() => false,
      },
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

/// Détail structuré d'un échec de connexion au compositeur (null si réussi ou
/// en cours). Permet à la couche UI de traduire [CompositorBootFailure.reasonKey].
final compositorBootFailureProvider = Provider<CompositorBootFailure?>((ref) {
  return ref.watch(
    compositorBootProvider.select(
      (async) => switch (async.value) {
        final CompositorBootFailure failure => failure,
        _ => null,
      },
    ),
  );
});

/// Avertissements non bloquants émis à la connexion du compositeur (ex. second
/// Xwayland indisponible sous gamescope).
final compositorBootWarningsProvider = Provider<List<CompositorWarning>>((ref) {
  return ref.watch(
    compositorBootProvider.select((async) => async.value?.warnings ?? const []),
  );
});
