// switch_launcher — application shell (top level).
//
// Thin entry point: mount a [ProviderScope], gate the UI on the async backend
// bootstrap (config → input → Sway/lifecycle), and render the router once ready.
// All wiring lives in the providers under src/providers/; this file only chooses
// between the splash/diagnostic screen and the real router-driven app, and hosts
// the global toast layer. Designed to fail soft (§9): a hard startup error shows
// a diagnostic screen instead of crashing the supervised kiosk session.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/input/navigation_input_region.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/app/router.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_loader.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/audio/application/sound_player.dart';
import 'package:switch_launcher/src/providers/audio_providers.dart';
import 'package:switch_launcher/src/providers/bootstrap.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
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
      overrides: [soundEffectsProvider.overrideWithValue(sounds)],
      child: const LauncherViewsRoot(child: LauncherApp()),
    ),
  );
}

/// Opens the sound output named by `sound_device`; a missing or invalid config
/// falls back to `default` and is reported by the bootstrap instead.
Future<void> _startSounds(SoundEffects sounds) async {
  var device = const Settings().soundDevice;
  try {
    device = (await ConfigLoader().load()).settings.soundDevice;
  } catch (_) {}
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
    // Déclenche l'écoute globale des inputs et du cycle de vie sans invalider MaterialApp
    ref.watch(shellControllerProvider.notifier);

    return NavigationInputRegion(
      onNavigate: ref.read(shellControllerProvider.notifier).navigate,
      child: Stack(
        children: [
          if (child != null) child!,
          // RepaintBoundary limite les invalidations de peinture du toast ; il ne
          // constitue pas une garantie de build ou de cache raster.
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: RepaintBoundary(child: _GlobalToastLayer()),
          ),
        ],
      ),
    );
  }
}

/// Couche d'affichage réactive des Toasts avec animation fluide (Switch-like)
class _GlobalToastLayer extends ConsumerWidget {
  const _GlobalToastLayer();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = ref.watch(toastProvider);
    final theme = ref.watch(themeProvider);
    // Same unit as the overlays: screen height, then the interface size.
    final unit =
        theme.overlay.scaleFor(MediaQuery.sizeOf(context).height) *
        ref.watch(settingsProvider.select((s) => s.uiScale));

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 200),
      reverseDuration: const Duration(milliseconds: 150),
      transitionBuilder: (child, animation) {
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position:
                Tween<Offset>(
                  begin: const Offset(0, 0.25),
                  end: Offset.zero,
                ).animate(
                  CurvedAnimation(
                    parent: animation,
                    curve: Curves.easeOutCubic,
                  ),
                ),
            child: child,
          ),
        );
      },
      child: message == null
          ? const SizedBox.shrink()
          : _ToastPill(
              key: ValueKey(message),
              message: message,
              theme: theme,
              unit: unit,
            ),
    );
  }
}

class _ToastPill extends StatelessWidget {
  const _ToastPill({
    super.key,
    required this.message,
    required this.theme,
    required this.unit,
  });

  final String message;
  final LauncherTheme theme;
  final double unit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: 28 * unit),
      child: Center(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: const Color(0xF23A3A3A), // Noir Switch opaque à 92%
            borderRadius: BorderRadius.circular(14 * unit),
            border: Border.all(
              color: theme.accent.withValues(alpha: 0.5),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.4),
                blurRadius: 16 * unit,
                offset: Offset(0, 4 * unit),
              ),
            ],
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 26 * unit,
              vertical: 14 * unit,
            ),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: theme
                  .scaledTextStyle(
                    theme.material.textTheme.bodyLarge,
                    unit,
                    theme.onSurface,
                    weight: FontWeight.w700,
                  )
                  .copyWith(
                    fontFamily: LauncherTheme.fontFamily,
                    decoration: TextDecoration
                        .none, // Empêche les soulignés jaunes sans Scaffold
                  ),
            ),
          ),
        ),
      ),
    );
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
