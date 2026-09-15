// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/presentation/overlay_menu.dart';
import 'package:switch_launcher/src/providers/sway_providers.dart';

class PauseOverlay extends ConsumerWidget {
  const PauseOverlay({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible =
        ref.watch(overlayProvider.select((choice) => choice != null));
    if (!visible) return const SizedBox.shrink();
    final snapshot = ref.watch(lifecycleSnapshotProvider).value;
    final title = snapshot?.title ??
        ref.read(appControllerProvider)?.active?.entry.title ??
        '';
    return OverlayMenu(appTitle: title);
  }
}
