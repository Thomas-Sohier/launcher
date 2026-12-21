// "Launching RetroArch…" — the launcher owns the screen until the
// application's window is correlated, which can take up to `launch_timeout_ms`
// on a cold start. Without this card nothing moves after A: the focused tile
// looks stuck and the player presses A again.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/lifecycle/lifecycle_state.dart';
import 'package:switch_launcher/src/providers/compositor_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class LaunchNotice extends ConsumerWidget {
  const LaunchNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final tokens = theme.overlay;
    final scale =
        tokens.scaleFor(MediaQuery.sizeOf(context).height) * scope.uiScale;
    // The state, not `ControllerSignal.launching`: the signal marks the press,
    // the FSM holds `starting` until the window is up (or the launch times
    // out), so the scrim stays for exactly as long as the launcher is frozen.
    final snapshot = ref.watch(
      lifecycleSnapshotProvider.select(
        (async) => async.value?.state == LifecycleState.starting
            ? async.value?.title
            : null,
      ),
    );

    return AnimatedSwitcher(
      duration: tokens.animation,
      child: snapshot == null
          ? const SizedBox.shrink()
          : ColoredBox(
              key: const ValueKey('launch-notice'),
              color: theme.launchScrim,
              child: Center(
                // One announcement for the whole card: the label names the
                // application, the card below is its visual form.
                child: Semantics(
                  liveRegion: true,
                  excludeSemantics: true,
                  label: strings.labelled('Launching', snapshot),
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.headerHorizontalPadding * scale,
                      vertical: tokens.headerVerticalPadding * scale,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.panel,
                      borderRadius: BorderRadius.circular(
                        tokens.panelRadius * scale,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: .45),
                          blurRadius: 40 * scale,
                          offset: Offset(0, 12 * scale),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox.square(
                          dimension: 54 * scale,
                          child: CircularProgressIndicator(
                            strokeWidth: 5,
                            strokeCap: StrokeCap.round,
                            color: theme.accent,
                            backgroundColor: theme.divider,
                          ),
                        ),
                        SizedBox(width: tokens.itemHorizontalPadding * scale),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              snapshot,
                              style: theme.scaledTextStyle(
                                theme.material.textTheme.titleLarge,
                                scale,
                                theme.onSurface,
                              ),
                            ),
                            Text(
                              strings.text('Starting…'),
                              style: theme.scaledTextStyle(
                                theme.material.textTheme.bodyLarge,
                                scale,
                                theme.muted,
                              ),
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
