// "Launching RetroArch…" — the launcher owns the screen until the
// application's window is correlated, which can take up to `launch_timeout_ms`
// on a cold start. Without this card nothing moves after A: the focused tile
// looks stuck and the player presses A again.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';

class LaunchNotice extends ConsumerWidget {
  const LaunchNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // From the A press until the player is back at the launcher: a Steam
    // game has no process to follow for a while, and its window is found
    // before it draws. Behind a drawing game the veil is not seen.
    final snapshot = ref.watch(
      lifecycleSnapshotProvider.select(
        (async) => async.value?.launching == true ? async.value?.title : null,
      ),
    );
    return LauncherStyleScope.modal(
      child: Builder(builder: (context) => _notice(context, snapshot)),
    );
  }

  Widget _notice(BuildContext context, String? snapshot) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;

    return AnimatedSwitcher(
      duration: modal.animation,
      child: snapshot == null
          ? const SizedBox.shrink()
          : ColoredBox(
              key: const ValueKey('launch-notice'),
              color: style.colors.scrimLaunch,
              child: Center(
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
                            Text(
                              strings.text('B to cancel'),
                              style: style.text.bodyMuted,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}
