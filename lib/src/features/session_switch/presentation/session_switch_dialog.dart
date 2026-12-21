// Layer 5 — the "close the running software?" prompt.
//
// Same dialog language as the Power and Options menus: graphite panel over a
// dark scrim, a ruled list whose focused row wears the shared pulsing focus
// frame, and the button hints underneath. The message names both the session
// that will be closed and the application that will start.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/session_switch/application/session_switch_provider.dart';
import 'package:switch_launcher/src/features/session_switch/models/session_switch_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class SessionSwitchDialog extends ConsumerWidget {
  const SessionSwitchDialog({super.key});

  /// Destructive entry: the only row whose glyph is coloured.
  static const dangerColour = Color(0xFFFF6B6B);

  static const _icons = <SessionSwitchChoice, IconData>{
    SessionSwitchChoice.cancel: Icons.undo_rounded,
    SessionSwitchChoice.close: Icons.stop_circle_outlined,
  };

  static const _labels = <SessionSwitchChoice, String>{
    SessionSwitchChoice.cancel: 'Cancel',
    SessionSwitchChoice.close: 'Close and start',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(sessionSwitchProvider);
    if (state == null) return const SizedBox.shrink();
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final tokens = theme.overlay;
    final scale =
        tokens.scaleFor(MediaQuery.sizeOf(context).height) * scope.uiScale;

    return ColoredBox(
      color: theme.overlayScrim,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              key: const ValueKey('session-switch-dialog'),
              width: tokens.panelWidth * scale,
              decoration: BoxDecoration(
                color: tokens.panel,
                borderRadius: BorderRadius.circular(tokens.panelRadius * scale),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .45),
                    blurRadius: 40 * scale,
                    offset: Offset(0, 12 * scale),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.headerHorizontalPadding * scale,
                      vertical: tokens.headerVerticalPadding * scale,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: theme.accent,
                          size: tokens.itemIconSize * scale * 1.6,
                        ),
                        SizedBox(
                          width: tokens.itemHorizontalPadding * scale * .6,
                        ),
                        Expanded(
                          child: Text(
                            strings.text('Close software?'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.scaledTextStyle(
                              theme.material.textTheme.headlineSmall,
                              scale,
                              theme.onSurface,
                              weight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  ColoredBox(
                    color: theme.divider,
                    child: SizedBox(
                      height: scale.clamp(1.0, 2.0),
                      width: double.infinity,
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.headerHorizontalPadding * scale,
                      vertical: tokens.headerVerticalPadding * scale * .8,
                    ),
                    child: Text(
                      strings.closeToStart(
                        state.running.title,
                        state.target.title,
                      ),
                      style: theme.scaledTextStyle(
                        theme.material.textTheme.bodyLarge,
                        scale,
                        theme.muted,
                      ),
                    ),
                  ),
                  for (final choice in SessionSwitchChoice.values)
                    Touchable(
                      target: TouchItem(TouchArea.choice, choice),
                      child: _SessionSwitchItem(
                        choice: choice,
                        icon: _icons[choice] ?? Icons.circle_outlined,
                        label: strings.text(_labels[choice] ?? ''),
                        scale: scale,
                      ),
                    ),
                  SizedBox(height: tokens.itemInset * scale),
                  ModalHintFooter(
                    unit: scale,
                    hints: [
                      ControllerHint(
                        button: 'B',
                        label: strings.text('Cancel'),
                        unit: scale,
                      ),
                      ControllerHint(
                        button: 'A',
                        label: strings.text('OK'),
                        unit: scale,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SessionSwitchItem extends ConsumerWidget {
  const _SessionSwitchItem({
    required this.choice,
    required this.icon,
    required this.label,
    required this.scale,
  });

  final SessionSwitchChoice choice;
  final IconData icon;
  final String label;
  final double scale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      sessionSwitchProvider.select((state) => state?.selected == choice),
    );
    final theme = context.launcher.theme;
    final tokens = theme.overlay;
    final destructive = choice == SessionSwitchChoice.close;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.itemInset * scale,
        vertical: tokens.itemInset * scale * .3,
      ),
      child: FocusFrame(
        active: highlighted,
        unit: scale,
        radius: 4 * scale,
        child: AnimatedContainer(
          duration: tokens.animation,
          curve: Curves.easeOutCubic,
          height: tokens.itemHeight * scale,
          padding: EdgeInsets.symmetric(
            horizontal: tokens.itemHorizontalPadding * scale,
          ),
          decoration: BoxDecoration(
            color: highlighted ? tokens.focusedFill : Colors.transparent,
            borderRadius: BorderRadius.circular(4 * scale),
          ),
          child: Row(
            children: [
              Icon(
                icon,
                color: destructive
                    ? SessionSwitchDialog.dangerColour
                    : theme.onSurface,
                size: tokens.itemIconSize * scale,
              ),
              SizedBox(width: tokens.itemHorizontalPadding * scale * .7),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.titleLarge,
                    scale,
                    theme.onSurface,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
