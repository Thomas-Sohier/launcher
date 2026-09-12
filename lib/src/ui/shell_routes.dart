// Route containers — the only Consumer widgets in the UI tree.
//
// They read providers and hand plain, immutable props to the pure presentation
// widgets (HomeScreen, OverlayMenu, SettingsPage), keeping those leaf widgets
// free of Riverpod. Input handling lives entirely in ShellController.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/config_providers.dart';
import '../providers/sway_providers.dart';
import '../providers/ui_state.dart';
import 'home_screen.dart';
import 'overlay_menu.dart';
import 'settings_page.dart';

/// Home grid with the pause overlay stacked on top (`/`).
class HomeContainer extends ConsumerWidget {
  const HomeContainer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final overlay = ref.watch(overlayProvider);

    return Scaffold(
      backgroundColor: theme.background,
      body: Stack(
        children: [
          HomeScreen(
            settings: ref.watch(settingsProvider),
            theme: theme,
            focus: ref.watch(focusProvider),
            assetsRoot: ref.watch(assetsRootProvider),
          ),
          if (overlay != null)
            Positioned.fill(
              child: OverlayMenu(
                theme: theme,
                appTitle: ref.watch(appControllerProvider)?.active?.entry.title ?? '',
                selected: overlay,
              ),
            ),
        ],
      ),
    );
  }
}

/// Switch-style System Settings route (`/settings`).
class SettingsContainer extends ConsumerWidget {
  const SettingsContainer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    return Scaffold(
      backgroundColor: theme.background,
      body: SettingsPage(
        nav: ref.watch(settingsNavProvider),
        view: ref.watch(settingsViewProvider),
        settings: ref.watch(settingsProvider),
        theme: theme,
      ),
    );
  }
}
