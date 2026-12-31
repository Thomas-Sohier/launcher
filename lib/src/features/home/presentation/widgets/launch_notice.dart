// "Launching RetroArch…" — the launcher owns the screen until the
// application's window is correlated, which can take up to `launch_timeout_ms`
// on a cold start. Without this screen nothing moves after A: the focused tile
// looks stuck and the player presses A again.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/energy/application/energy_log.dart';
import 'package:switch_launcher/src/features/energy/models/energy_forecast.dart';
import 'package:switch_launcher/src/features/home/application/launch_origin_tracker.dart';
import 'package:switch_launcher/src/features/home/application/launch_profile_latch.dart';
import 'package:switch_launcher/src/features/perf_profiles/models/game_perf_profile.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_labels.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_snapshot.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/providers/perf_providers.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';

class LaunchNotice extends ConsumerStatefulWidget {
  const LaunchNotice({super.key});

  @override
  ConsumerState<LaunchNotice> createState() => _LaunchNoticeState();
}

class _LaunchNoticeState extends ConsumerState<LaunchNotice> {
  String? _trackedId;
  Rect? _originRect;

  @override
  Widget build(BuildContext context) {
    // From the A press until the player is back at the launcher: a Steam
    // game has no process to follow for a while, and its window is found
    // before it draws. Behind a drawing game the screen is not seen, and it
    // comes to rest.
    final (title, id, handedOver, closing) = ref.watch(
      lifecycleSnapshotProvider.select((async) {
        return switch (async.value) {
          FollowedSession(
            state: LifecycleState.stopping,
            :final title,
            :final applicationId,
          ) =>
            (title, applicationId, false, true),
          PendingLaunch(:final title, :final applicationId) => (
            title,
            applicationId,
            false,
            false,
          ),
          FollowedSession(
            launching: true,
            :final title,
            :final applicationId,
            :final applicationOnScreen,
          ) =>
            (title, applicationId, applicationOnScreen, false),
          null ||
          NoSession() ||
          FollowedSession() => (null, null, false, false),
        };
      }),
    );
    // Null for an application that left the catalogue: the screen then draws
    // its generated cover.
    final artwork = id == null
        ? null
        : ref.watch(
            catalogApplicationsProvider.select(
              (applications) => applications
                  .where((application) => application.id == id)
                  .firstOrNull
                  ?.artwork,
            ),
          );
    // The profiles are read once for the whole run (the applier needs them as
    // soon as the game runs): nothing is re-read here.
    final profile = closing || id == null
        ? null
        : ref.watch(
            perfProfilesProvider.select((p) => p.value?.effectiveFor(id)),
          );
    final latched =
        !closing && id != null && ref.watch(launchProfileLatchProvider) == id;
    final battery = closing || id == null
        ? null
        : ref.watch(
            batteryStatusProvider.select(
              (b) => b == null || b.pluggedIn
                  ? null
                  : (percent: b.percent, fullWattHours: b.fullWattHours),
            ),
          );
    final estimate = battery == null || id == null
        ? null
        : ref.watch(
            energyLogProvider.select((games) {
              final log = games.value;
              if (log == null) return null;
              final mode = profile?.performanceProfile;
              final tdp = mode == null || mode == customProfile
                  ? profile?.tdpWatts
                  : null;
              return estimateRemainingBattery(
                log,
                game: id,
                percent: battery.percent,
                fullWattHours: battery.fullWattHours,
                tdpWatts: tdp,
              );
            }),
          );
    if (id == null || closing) {
      _trackedId = null;
      _originRect = null;
    } else if (id != _trackedId) {
      _trackedId = id;
      _originRect = ref.read(launchOriginTrackerProvider).rectOf(id);
    }
    return ModalScope(
      builder: (context) => _notice(
        context,
        title,
        artwork,
        profile,
        estimate,
        latched,
        handedOver,
        originRect: _originRect,
        closing: closing,
      ),
    );
  }

  /// "60 FPS · 15 W · FSR" from the fields the profile sets.
  static String _summary(AppStrings strings, GamePerfProfile profile) {
    final mode = profile.performanceProfile;
    final fps = profile.fpsLimit;
    final filter = profile.scalingFilter;
    return [
      if (mode != null && mode != customProfile) quickModeLabel(strings, mode),
      if (fps != null)
        if (fps == 0) strings.text('Unlimited FPS') else '$fps FPS',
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
    Uri? artwork,
    GamePerfProfile? profile,
    Duration? batteryEstimate,
    bool latched,
    bool handedOver, {
    Rect? originRect,
    bool closing = false,
  }) {
    final strings = context.launcher.strings;
    final motion = context.motion;
    final summary = profile == null || profile.isEmpty
        ? ''
        : _summary(strings, profile);

    // The fading screen lets touches through: the home is back already.
    return IgnorePointer(
      ignoring: snapshot == null,
      child: AnimatedSwitcher(
        duration: motion.slow,
        switchInCurve: motion.standard,
        switchOutCurve: motion.standard,
        child: snapshot == null
            ? const SizedBox.shrink()
            // One announcement for the whole screen: the label names the
            // application, the screen below is its visual form.
            : Semantics(
                key: ValueKey(closing ? 'close-notice' : 'launch-notice'),
                liveRegion: true,
                excludeSemantics: true,
                label: strings.labelled(
                  closing ? 'Closing' : 'Launching',
                  snapshot,
                ),
                child: SizedBox.expand(
                  child: LaunchScreen(
                    handedOver: closing ? false : handedOver,
                    originRect: closing ? null : originRect,
                    title: snapshot,
                    status: strings.text(closing ? 'Closing…' : 'Starting…'),
                    artwork: fileImage(
                      AppArtwork.resolve(context.launcher.assetsRoot, artwork),
                    ),
                    fallback: LayoutBuilder(
                      builder: (context, constraints) => AppPlaceholderCover(
                        title: snapshot,
                        height: constraints.maxHeight,
                        showCaption: false,
                      ),
                    ),
                    profile: closing || summary.isEmpty
                        ? null
                        : strings.labelled('Profile', summary),
                    batteryEstimate: closing || batteryEstimate == null
                        ? null
                        : strings.batteryEstimate(batteryEstimate),
                    message: !closing && latched
                        ? strings.text('The game profile will open when ready')
                        : null,
                    // Right-aligned, B last: it stays put when Y goes.
                    hints: closing
                        ? const []
                        : [
                            if (!latched && summary.isNotEmpty)
                              ControllerHint(
                                button: 'Y',
                                label: strings.text('Game profile'),
                              ),
                            ControllerHint(
                              button: 'B',
                              label: strings.text('Cancel'),
                            ),
                          ],
                  ),
                ),
              ),
      ),
    );
  }
}
