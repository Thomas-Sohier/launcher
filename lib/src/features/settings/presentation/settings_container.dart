// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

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
        strings: ref.watch(stringsProvider),
      ),
    );
  }
}
