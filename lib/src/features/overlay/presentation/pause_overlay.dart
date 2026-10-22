// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/features/power/presentation/power_confirm_dialog.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';

class PauseOverlay extends ConsumerWidget {
  const PauseOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(
      overlayProvider.select((choice) => choice != null),
    );
    final nativeWindowVisible = ref.watch(
      launcherViewsProvider.select((views) => views.nativeGuideVisible),
    );
    if (!visible || nativeWindowVisible) {
      return const SizedBox.shrink();
    }
    final snapshot = ref.watch(lifecycleSnapshotProvider).value;
    final active = ref.read(appControllerProvider)?.active;
    final title = snapshot?.title ?? active?.entry.title ?? '';
    final sessionKind = active?.entry.launchSpec.profile == AppProfile.realtime
        ? OverlaySessionKind.moonlightActive
        : OverlaySessionKind.localPaused;
    return Stack(
      fit: StackFit.expand,
      children: [
        OverlayMenu(
          appTitle: title,
          sessionKind: sessionKind,
          artwork: active?.entry.artwork,
        ),
        // Same composition as the native Guide view: the Guide menu's Power
        // row opens the dock's modal above this surface.
        const PowerMenu(),
        const PowerConfirmDialog(),
      ],
    );
  }
}
