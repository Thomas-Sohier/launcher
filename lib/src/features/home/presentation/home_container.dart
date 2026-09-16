// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/presentation/home_screen.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/dock.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/page_indicator.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/session_resume_banner.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/tile_row.dart';
import 'package:switch_launcher/src/features/overlay/presentation/pause_overlay.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_ports.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';

/// Home route; navigation subscriptions stay in the changing subtree.
class HomeContainer extends ConsumerWidget {
  const HomeContainer({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    backgroundColor: ref.watch(themeProvider).background,
    body: const Stack(
      children: [
        _HomeContent(),
        _RetainedSessionHost(),
        Positioned.fill(child: PauseOverlay()),
      ],
    ),
  );
}

class _RetainedSessionHost extends ConsumerWidget {
  const _RetainedSessionHost();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshot = ref.watch(lifecycleSnapshotProvider).value;
    if (snapshot?.guideState != GuideSessionState.retained) {
      return const SizedBox.shrink();
    }
    final controller = ref.read(appControllerProvider);
    final active = controller?.active;
    if (controller == null || active == null) {
      return const SizedBox.shrink();
    }
    return Align(
      alignment: Alignment.topRight,
      child: Padding(
        padding: const EdgeInsets.only(top: 92, right: 40, left: 40),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SessionResumeBanner(
            title: active.entry.title,
            remote: active.entry.launchSpec.profile == AppProfile.realtime,
            strings: ref.watch(stringsProvider),
            onResume: () => unawaited(controller.returnToSession()),
          ),
        ),
      ),
    );
  }
}

class _HomeContent extends ConsumerWidget {
  const _HomeContent();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(themeProvider);
    final dock = ref.watch(focusProvider.select((s) => s.dock));
    return HomeScreen(
      settings: ref.watch(homeSettingsProvider),
      theme: theme,
      selectedFolder: ref.watch(focusProvider.select((s) => s.currentFolder)),
      section: ref.watch(focusProvider.select((s) => s.currentSection)),
      assetsRoot: ref.watch(assetsRootProvider),
      strings: ref.watch(stringsProvider),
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
    strings: ref.watch(stringsProvider),
  );
}
