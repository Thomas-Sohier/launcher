// switch_launcher — application shell (top level).
//
// Thin entry point: mount a [ProviderScope], gate the UI on the async backend
// bootstrap (config → input → Sway/lifecycle), and render the router once ready.
// All wiring lives in the providers under src/providers/; this file only chooses
// between the splash/diagnostic screen and the real router-driven app, and hosts
// the global toast layer. Designed to fail soft (§9): a hard startup error shows
// a diagnostic screen instead of crashing the supervised kiosk session.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/providers/bootstrap.dart';
import 'src/providers/config_providers.dart';
import 'src/providers/shell_controller.dart';
import 'src/providers/ui_state.dart';
import 'src/ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: LauncherApp()));
}

/// Gates on the backend bootstrap: splash while loading, diagnostic on error,
/// the real app once ready.
class LauncherApp extends ConsumerWidget {
  const LauncherApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref.watch(bootstrapProvider).when(
          loading: () =>
              const _DiagnosticApp(message: 'Starting…', spinner: true),
          error: (e, _) => _DiagnosticApp(message: 'Startup failed:\n$e'),
          data: (_) => const _LauncherRoot(),
        );
  }
}

/// The router-driven app. Activating [shellControllerProvider] here wires all
/// input/controller routing for the session; the builder hosts a global toast
/// layer above every route.
class _LauncherRoot extends ConsumerWidget {
  const _LauncherRoot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(shellControllerProvider); // activate input routing + stream wiring
    final theme = ref.watch(themeProvider);

    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: theme.material,
      routerConfig: ref.watch(goRouterProvider),
      builder: (context, child) {
        return Stack(
          children: [
            child ?? const SizedBox.shrink(),
            Consumer(
              builder: (context, ref, _) {
                final msg = ref.watch(toastProvider);
                if (msg == null) return const SizedBox.shrink();
                return _Toast(theme: theme, message: msg);
              },
            ),
          ],
        );
      },
    );
  }
}

/// Transient status message pinned near the bottom, above every route.
class _Toast extends StatelessWidget {
  const _Toast({required this.theme, required this.message});
  final LauncherTheme theme;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 24,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.85),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.accent.withValues(alpha: 0.4)),
          ),
          child: Text(message,
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.onSurface, fontSize: 16)),
        ),
      ),
    );
  }
}

/// Fallback UI for startup errors / loading.
class _DiagnosticApp extends StatelessWidget {
  const _DiagnosticApp({required this.message, this.spinner = false});
  final String message;
  final bool spinner;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (spinner) const CircularProgressIndicator(),
              if (spinner) const SizedBox(height: 24),
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, fontSize: 18),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
