// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_views.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/presentation/close_game_dialog.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/features/overlay/presentation/switch_game_dialog.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_menu.dart';
import 'package:switch_launcher/src/features/session_switch/presentation/session_switch_dialog.dart';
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
    // The native window covers the screen: nothing to fade here.
    if (nativeWindowVisible) return const SizedBox.shrink();
    return ModalPresence(child: visible ? const GuideOverlayContent() : null);
  }
}

/// The Guide stack shared by the fallback single-view [PauseOverlay] and the
/// native Guide view: the menu plus the modals its rows open.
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
        // Above the menu: game profile (quick menu), switch game and its
        // confirmation, close game.
        const QuickMenu(),
        const SwitchGameDialog(),
        const SessionSwitchDialog(),
        const CloseGameDialog(),
      ],
    );
  }
}
