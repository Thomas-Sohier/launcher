// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/help/help_bubble.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/presentation/remove_confirm_dialog.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/diagnostics/build_counter.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Switch-style System Settings route (`/settings`).
class SettingsContainer extends ConsumerWidget {
  const SettingsContainer({super.key, this.buildCounter});

  /// Optional instrumentation hook used by rebuild tests; not a performance
  /// promise and never required by the application.
  final BuildCounter? buildCounter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    buildCounter?.markBuild();
    return LauncherRouteScaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          SettingsPage(
            // Navigation is subscribed to by the sidebar/content/footer hosts,
            // not here: moving the cursor must not rebuild the page composition.
            nav: null,
            // The About rows report the display the kiosk runs on: only the
            // screen knows its size, so the page hands it in.
            view: ref
                .watch(settingsViewProvider)
                .withScreenSize(
                  MediaQuery.sizeOf(context) *
                      MediaQuery.devicePixelRatioOf(context),
                ),
            // Read, not watched: the content and hint hosts subscribe to the
            // settings themselves, so a save does not rebuild the whole page.
            settings: ref.read(settingsProvider),
          ),
          const RemoveConfirmDialog(),
          const HelpBubble(),
        ],
      ),
    );
  }
}
