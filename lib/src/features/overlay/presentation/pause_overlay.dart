// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/features/power/presentation/power_confirm_dialog.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';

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
    return const GuideOverlayContent();
  }
}

/// The Guide stack shared by the fallback single-view [PauseOverlay] and the
/// native Guide view: the menu plus the Power modals its Power row opens.
class GuideOverlayContent extends ConsumerWidget {
  const GuideOverlayContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snapshotTitle = ref.watch(
      lifecycleSnapshotProvider.select((s) => s.value?.title),
    );
    final active = ref.read(appControllerProvider)?.active;
    final title = snapshotTitle ?? active?.entry.title ?? '';
    return Stack(
      fit: StackFit.expand,
      children: [
        OverlayMenu(appTitle: title, artwork: active?.entry.artwork),
        // Same composition as the native Guide view: the Guide menu's Power
        // row opens the dock's modal above this surface.
        const PowerMenu(),
        const PowerConfirmDialog(),
      ],
    );
  }
}
