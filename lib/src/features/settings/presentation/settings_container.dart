// Riverpod adapters subscribe close to the UI that changes. Services stay in providers.

import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/features/help/help_bubble.dart';
import 'package:switch_launcher/src/features/session_switch/presentation/session_exit_confirm_dialog.dart';
import 'package:switch_launcher/src/features/settings/presentation/overscan_calibration_dialog.dart';
import 'package:switch_launcher/src/features/settings/presentation/phone_import_dialogs.dart';
import 'package:switch_launcher/src/features/settings/presentation/remove_confirm_dialog.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/wifi_band_dialog.dart';
import 'package:switch_launcher/src/features/update/presentation/release_notes_dialog.dart';
import 'package:switch_launcher/src/shared/diagnostics/build_counter.dart';

/// Switch-style System Settings route (`/settings`).
class SettingsContainer extends StatelessWidget {
  const SettingsContainer({super.key, this.buildCounter});

  /// Optional instrumentation hook used by rebuild tests; not a performance
  /// promise and never required by the application.
  final BuildCounter? buildCounter;

  @override
  Widget build(BuildContext context) {
    buildCounter?.markBuild();
    // Subscribes to nothing: every region of the page follows what it shows.
    return const LauncherRouteScaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          SettingsPage(),
          RemoveConfirmDialog(),
          WifiBandDialog(),
          OverscanCalibrationDialog(),
          SessionExitConfirmDialog(),
          ReleaseNotesDialog(),
          PhoneImportDialog(),
          TunnelConfirmDialog(),
          HelpBubble(),
        ],
      ),
    );
  }
}
