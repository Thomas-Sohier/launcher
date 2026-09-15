import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controllers_page.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/input_providers.dart';

/// Route shell for controller management. Provider subscriptions are added in
/// the data step; this initial shell keeps the page independently previewable.
class ControllersContainer extends ConsumerWidget {
  const ControllersContainer({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final strings = ref.watch(stringsProvider);
    final devices = ref.watch(controllersDevicesProvider);
    final selectedIndex = ref.watch(
        controllersNavigationProvider.select((state) => state.selectedIndex));
    return Scaffold(
      backgroundColor: theme.background,
      body: ControllersPage(
        theme: theme,
        strings: strings,
        devices: devices,
        selectedIndex: selectedIndex,
        onSelect: ref.read(controllersNavigationProvider.notifier).select,
        onRefresh: () => ref.read(inputServiceProvider).rescan(),
      ),
    );
  }
}
