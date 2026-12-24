// Where Riverpod hands the ambient values to [LauncherScope].

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/feedback_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Feeds [LauncherScope] from the configuration providers.
class LauncherScopeHost extends ConsumerWidget {
  const LauncherScopeHost({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LauncherScope(
    theme: ref.watch(themeProvider),
    strings: ref.watch(stringsProvider),
    assetsRoot: ref.watch(assetsRootProvider),
    uiScale: ref.watch(settingsProvider.select((s) => s.uiScale)),
    feedback: ref.watch(focusFeedbackProvider),
    child: child,
  );
}

/// Shell of a full-screen route: the scope host plus a [Scaffold] painted with
/// the theme background. Only the background colour is watched, so an accent
/// or metric change does not rebuild the root.
class LauncherRouteScaffold extends ConsumerWidget {
  const LauncherRouteScaffold({super.key, required this.body});

  final Widget body;

  @override
  Widget build(BuildContext context, WidgetRef ref) => LauncherScopeHost(
    child: Scaffold(
      backgroundColor: ref.watch(
        themeProvider.select((t) => t.colors.background),
      ),
      body: body,
    ),
  );
}
