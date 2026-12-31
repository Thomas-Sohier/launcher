// switch_launcher — application shell (top level).
//
// Thin entry point: mount a [ProviderScope], gate the UI on the async backend
// bootstrap (config → input → Sway/lifecycle), and render the router once ready.
// All wiring lives in the providers under src/providers/; this file only chooses
// between the splash/diagnostic screen and the real router-driven app, and hosts
// the global toast layer. Designed to fail soft (§9): a hard startup error shows
// a diagnostic screen instead of crashing the supervised kiosk session.

import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/battery_eco_controller.dart';
import 'package:switch_launcher/src/app/frame_monitor.dart';
import 'package:switch_launcher/src/app/freeze_when_hidden.dart';
import 'package:switch_launcher/src/app/image_cache_trimmer.dart';
import 'package:switch_launcher/src/app/input/navigation_input_region.dart';
import 'package:switch_launcher/src/app/input/wake_shield.dart';
import 'package:switch_launcher/src/app/launcher_binding.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/app/level_osd_layer.dart';
import 'package:switch_launcher/src/app/low_battery_alerts.dart';
import 'package:switch_launcher/src/app/motion_gate.dart';
import 'package:switch_launcher/src/app/power_source_profile_controller.dart';
import 'package:switch_launcher/src/app/router.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/app/toast_layer.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/artwork_search/presentation/artwork_search_dialog.dart';
import 'package:switch_launcher/src/features/artwork_search/presentation/cover_actions_dialog.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/features/text_entry/presentation/text_entry_layer.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/providers/dock_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';
import 'package:switch_launcher/src/providers/led_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/providers/panel_saving_providers.dart';
import 'package:switch_launcher/src/providers/rumble_providers.dart';
import 'package:switch_launcher/src/providers/screen_idle_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/logging/launcher_logging.dart';

Future<void> main() async {
  LauncherBinding.ensureInitialized();
  _installLogging();
  final inputPlumber = await detectInputPlumber();
  // Audio is best-effort and off the boot path: the worker opens the sound
  // output while the rest of the backend starts, and stays silent if no
  // device is found.
  final sounds = SoundEffects(output: platformSoundOutput());
  unawaited(_startSounds(sounds));
  // Startup errors are rendered by LauncherApp; automatic retries would hide
  // a timeout and keep the old asynchronous work alive indefinitely.
  runWidget(
    ProviderScope(
      retry: (_, __) => null,
      overrides: [
        soundEffectsProvider.overrideWithValue(sounds),
        inputPlumberPresentProvider.overrideWithValue(inputPlumber),
      ],
      child: const LauncherViewsRoot(child: LauncherApp()),
    ),
  );
}

/// Journal centralisé (stderr + `launcher.log`) et capture des erreurs Flutter
/// et asynchrones non rattrapées, qui sinon se perdent sans trace sur la cible.
void _installLogging() {
  LauncherLogging.install(
    environment: Platform.environment,
    defaultLevel: kReleaseMode ? Level.INFO : Level.FINE,
  );
  Log.app.info(
    'switch_launcher starting (pid $pid, ${kReleaseMode ? 'release' : 'debug'}, '
    'level ${Logger.root.level.name})',
  );
  final previousOnError = FlutterError.onError;
  FlutterError.onError = (details) {
    Log.app.severe(
      'Flutter error: ${details.exceptionAsString()}',
      details.exception,
      details.stack,
    );
    previousOnError?.call(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    Log.app.severe('Uncaught error', error, stack);
    return true;
  };
}

/// Opens the sound output named by `sound_device`; a missing or invalid config
/// falls back to `default` and is reported by the bootstrap instead.
Future<void> _startSounds(SoundEffects sounds) async {
  var device = const Settings().sound.device;
  try {
    device = (await ConfigLoader().load()).settings.sound.device;
  } catch (error) {
    Log.audio.fine('sound device not read, using the default', error);
  }
  await sounds.start(device: device);
}

/// Écran d'aiguillage principal selon le bootstrap asynchrone (Sway, config, input).
class LauncherApp extends ConsumerWidget {
  const LauncherApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(bootstrapProvider)
        .when(
          loading: () =>
              const _DiagnosticApp(message: 'Starting…', spinner: true),
          error: (err, _) => _DiagnosticApp(message: 'Startup failed:\n$err'),
          data: (_) => const _LauncherAppShell(),
        );
  }
}

/// Coquille de l'application : configure MaterialApp.router de manière pérenne.
/// Ce widget NE DOIT PAS être reconstruit lors des changements d'état fréquents.
class _LauncherAppShell extends ConsumerWidget {
  const _LauncherAppShell();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Écoute du thème uniquement pour la configuration de base de MaterialApp
    final theme = ref.watch(themeProvider.select((t) => t.material));
    final router = ref.watch(goRouterProvider);

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: theme,
      // Above the motion gate: a new accent applies at once.
      themeAnimationDuration: Duration.zero,
      routerConfig: router,
      builder: (context, child) {
        // Active le shell controller (gestion des gamepads & signaux Sway) une fois le MaterialApp prêt
        return _ShellHost(child: child);
      },
    );
  }
}

/// Hôte de premier plan : active le shellController et empile la couche de notification (Toast).
class _ShellHost extends ConsumerWidget {
  const _ShellHost({required this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Déclenche l'écoute globale des inputs et du cycle de vie sans invalider MaterialApp.
    ref.watch(shellControllerProvider.notifier);
    // Effets de bord en écoute seule : garder ces providers montés sans
    // reconstruire tout l'arbre de _ShellHost à chaque changement d'état.
    ref
      ..listen(lowBatteryAlertsProvider, (_, _) {})
      ..listen(batteryEcoStateProvider, (_, _) {})
      ..listen(powerSourceProfileStateProvider, (_, _) {})
      ..listen(frameMonitorProvider, (_, _) {})
      ..listen(coveredMainViewProvider, (_, _) {})
      ..listen(imageCacheTrimmerProvider, (_, _) {})
      // Effets de bord matériels hébergés ici plutôt que dans ShellController
      // afin qu'une réévaluation ne coupe jamais les abonnements d'entrées.
      ..listen(ledSyncProvider, (_, _) {})
      ..listen(rumbleSyncProvider, (_, _) {})
      ..listen(panelSavingSyncProvider, (_, _) {})
      ..listen(dockSyncProvider, (_, _) {})
      ..listen(wifiRecoveryProvider, (_, _) {})
      ..listen(controllerProfileSyncProvider, (_, _) {})
      ..listen(bootHealthMonitorProvider, (_, _) {})
      ..listen(passiveUpdateCheckProvider, (_, _) {})
      ..listen(mountRescanProvider, (_, _) {})
      ..listen(startupSoundProvider, (_, _) {});

    final shell = ref.read(shellControllerProvider.notifier);
    return MotionGate(
      child: NavigationInputRegion(
        onNavigate: shell.navigate,
        intercept: shell.wakeKey,
        capture: shell.typeKey,
        child: WakeShield(
          blanker: ref.watch(screenBlankerProvider),
          child: TouchInput(
            onTouch: shell.touch,
            child: Stack(
              children: [
                if (child != null) FreezeWhenHidden(child: child!),
                // Online cover search & actions modals, usable from Settings.
                const Positioned.fill(child: CoverActionsDialog()),
                const Positioned.fill(child: ArtworkSearchDialog()),
                // Virtual keyboard, above the page and under the toasts.
                const Positioned.fill(
                  child: RepaintBoundary(child: _MainViewTextEntryLayer()),
                ),
                // RepaintBoundary limite les invalidations de peinture du toast ; il ne
                // constitue pas une garantie de build ou de cache raster.
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: RepaintBoundary(child: ToastLayer()),
                ),
                // Volume / brightness indicator, top left (the volume keys' side).
                const Positioned(
                  left: 0,
                  top: 0,
                  child: RepaintBoundary(child: LevelOsdLayer()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Renders [TextEntryLayer] on the main view except when the native Guide view
/// is visible and already hosting it.
class _MainViewTextEntryLayer extends ConsumerWidget {
  const _MainViewTextEntryLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nativeWindowVisible = ref.watch(
      launcherViewsProvider.select((view) => view is GuideViewMenu),
    );
    if (nativeWindowVisible) return const SizedBox.shrink();
    return const TextEntryLayer();
  }
}

/// Écran de secours minimal (Kernel Panic / Fail-soft)
class _DiagnosticApp extends StatelessWidget {
  const _DiagnosticApp({required this.message, this.spinner = false});
  final String message;
  final bool spinner;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF101010),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (spinner)
                const SizedBox.square(
                  dimension: 36,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
              if (spinner) const SizedBox(height: 28),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 16,
                    fontFamily: 'monospace',
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
