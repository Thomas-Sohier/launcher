import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

/// Route shell for controller management. Provider subscriptions are added in
/// the data step; this initial shell keeps the page independently previewable.
class ControllersContainer extends ConsumerWidget {
  const ControllersContainer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final strings = ref.watch(stringsProvider);
    return Scaffold(
      backgroundColor: theme.background,
      body: ControllersPage(theme: theme, strings: strings, devices: const []),
    );
  }
}
