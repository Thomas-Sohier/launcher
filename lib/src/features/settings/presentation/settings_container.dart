// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/diagnostics/build_counter.dart';

/// Switch-style System Settings route (`/settings`).
class SettingsContainer extends ConsumerWidget {
  const SettingsContainer({super.key, this.buildCounter});

  /// Optional instrumentation hook used by rebuild tests; not a performance
  /// promise and never required by the application.
  final BuildCounter? buildCounter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    buildCounter?.markBuild();
    final theme = ref.watch(themeProvider);
    return Scaffold(
      backgroundColor: theme.background,
      body: SettingsPage(
        // Navigation is subscribed to by the sidebar/content/footer hosts,
        // not here: moving the cursor must not rebuild the page composition.
        nav: null,
        view: ref.watch(settingsViewProvider),
        settings: ref.watch(settingsProvider),
        theme: theme,
        strings: ref.watch(stringsProvider),
      ),
    );
  }
}
