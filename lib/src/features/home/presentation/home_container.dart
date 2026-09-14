// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/presentation/home_screen.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/dock.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/page_indicator.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/features/overlay/presentation/pause_overlay.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';

/// Home route; navigation subscriptions stay in the changing subtree.
class HomeContainer extends ConsumerWidget {
  const HomeContainer({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        backgroundColor: ref.watch(themeProvider).background,
        body: const Stack(
            children: [_HomeContent(), Positioned.fill(child: PauseOverlay())]),
      );
}

class _HomeContent extends ConsumerWidget {
  const _HomeContent();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final dock = ref.watch(focusProvider.select((s) => s.dock));
    return HomeScreen(
      settings: ref.watch(settingsProvider),
      theme: theme,
      selectedFolder: ref.watch(focusProvider.select((s) =>
          s.selectedNode is CatalogFolder
              ? s.selectedNode as CatalogFolder
              : s.currentFolder)),
      section: ref.watch(focusProvider.select((s) {
        final section = s.currentSection;
        final folder = s.currentFolder;
        if (folder == null) return section;
        return CatalogNodeSection(
            name: 'Accueil  ›  ${folder.title}', entries: s.currentEntries);
      })),
      assetsRoot: ref.watch(assetsRootProvider),
      tileRowBuilder: (metrics) => _FocusedTileRow(metrics: metrics),
      indicatorBuilder: (metrics) =>
          PageIndicator(indicatorHeight: metrics.indicatorHeight),
      dockBuilder: (metrics) =>
          Dock(actions: dock, theme: theme, metrics: metrics),
    );
  }
}

class _FocusedTileRow extends ConsumerWidget {
  const _FocusedTileRow({required this.metrics});
  final ResponsiveMetrics metrics;
  @override
  Widget build(BuildContext context, WidgetRef ref) => TileRow(
        entries: ref.watch(focusProvider.select((s) => s.currentEntries)),
        selectedIndex: ref.watch(selectedTileIndexProvider),
        focused: ref.watch(isTilesFocusedProvider),
        metrics: metrics,
        theme: ref.watch(themeProvider),
        assetsRoot: ref.watch(assetsRootProvider),
      );
}
