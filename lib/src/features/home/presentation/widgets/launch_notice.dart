// "Launching RetroArch…" — the launcher owns the screen until the
// application's window is correlated, which can take up to `launch_timeout_ms`
// on a cold start. Without this card nothing moves after A: the focused tile
// looks stuck and the player presses A again.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_labels.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/modal_panel.dart';

class LaunchNotice extends ConsumerWidget {
  const LaunchNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // From the A press until the player is back at the launcher: a Steam
    // game has no process to follow for a while, and its window is found
    // before it draws. Behind a drawing game the veil is not seen.
    final (title, id) = ref.watch(
      lifecycleSnapshotProvider.select(
        (async) => async.value?.launching == true
            ? (async.value?.title, async.value?.applicationId)
            : (null, null),
      ),
    );
    // The profiles are read once for the whole run (the applier needs them as
    // soon as the game runs): nothing is re-read here.
    final profile = id == null
        ? null
        : ref.watch(
            perfProfilesProvider.select((p) => p.value?.effectiveFor(id)),
          );
    final latched = id != null && ref.watch(launchProfileLatchProvider) == id;
    return ModalScope(
      builder: (context) => _notice(context, title, profile, latched),
    );
  }

  /// "60 FPS · 15 W · FSR" from the fields the profile sets.
  static String _summary(AppStrings strings, GamePerfProfile profile) {
    final mode = profile.performanceProfile;
    final fps = profile.fpsLimit;
    final filter = profile.scalingFilter;
    return [
      if (mode != null && mode != customProfile) quickModeLabel(strings, mode),
      if (fps != null) fps == 0 ? strings.text('Unlimited FPS') : '$fps FPS',
      // Outside the custom mode the power limit is not applied.
      if (profile.tdpWatts case final watts?
          when mode == null || mode == customProfile)
        '$watts W',
      if (filter != null) strings.text(quickFilterLabels[filter]!),
    ].join(' · ');
  }

  Widget _notice(
    BuildContext context,
    String? snapshot,
    GamePerfProfile? profile,
    bool latched,
  ) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;
    final summary = profile == null || profile.isEmpty
        ? ''
        : _summary(strings, profile);
    final cancel = Text(
      strings.text('B to cancel'),
      style: style.text.bodyMuted,
    );

    return AnimatedSwitcher(
      duration: modal.animation,
      child: snapshot == null
          ? const SizedBox.shrink()
          : ModalScrim(
              key: const ValueKey('launch-notice'),
              color: style.colors.scrimLaunch,
              // One announcement for the whole card: the label names the
              // application, the card below is its visual form.
              child: Semantics(
                liveRegion: true,
                excludeSemantics: true,
                label: strings.labelled('Launching', snapshot),
                child: Container(
                  padding: modal.headerPadding,
                  decoration: style.surfaces.panel,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: modal.spinnerSize,
                        child: CircularProgressIndicator(
                          strokeWidth: modal.spinnerStroke,
                          strokeCap: StrokeCap.round,
                          color: style.colors.accent,
                          backgroundColor: style.colors.divider,
                        ),
                      ),
                      SizedBox(width: modal.noticeGap),
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(snapshot, style: style.text.listItem),
                          Text(
                            strings.text('Starting…'),
                            style: style.text.bodyMuted,
                          ),
                          if (summary.isNotEmpty)
                            Text(
                              strings.labelled('Profile', summary),
                              style: style.text.body,
                            ),
                          if (latched) ...[
                            cancel,
                            SizedBox(height: modal.noticeHintGap),
                            Text(
                              strings.text(
                                'The game profile will open when ready',
                              ),
                              style: style.text.value,
                            ),
                          ] else if (summary.isNotEmpty) ...[
                            SizedBox(height: modal.noticeHintGap),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                cancel,
                                SizedBox(width: modal.noticeGap),
                                ControllerHint(
                                  button: 'Y',
                                  label: strings.text('Game profile'),
                                ),
                              ],
                            ),
                          ] else
                            cancel,
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}
