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
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';
import 'package:switch_launcher/src/shared/widgets/rule.dart';

class SessionSwitchDialog extends ConsumerWidget {
  const SessionSwitchDialog({super.key});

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
    return LauncherStyleScope.modal(
      child: Builder(builder: (context) => _panel(context, state)),
    );
  }

  Widget _panel(BuildContext context, SessionSwitchState state) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;

    return ColoredBox(
      color: style.colors.scrim,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              key: const ValueKey('session-switch-dialog'),
              width: modal.panelWidth,
              decoration: style.surfaces.panel,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: modal.headerPadding,
                    child: Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          color: style.colors.accent,
                          size: modal.headerIconSize,
                        ),
                        SizedBox(width: modal.headerIconGap),
                        Expanded(
                          child: Text(
                            strings.text('Close software?'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.text.dialogTitle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Rule(),
                  Padding(
                    padding: modal.messagePadding,
                    child: Text(
                      strings.closeToStart(
                        state.running.title,
                        state.target.title,
                      ),
                      style: style.text.bodyMuted,
                    ),
                  ),
                  for (final choice in SessionSwitchChoice.values)
                    Touchable(
                      target: TouchItem(TouchArea.choice, choice),
                      child: _SessionSwitchItem(
                        choice: choice,
                        icon: _icons[choice] ?? Icons.circle_outlined,
                        label: strings.text(_labels[choice] ?? ''),
                      ),
                    ),
                  SizedBox(height: modal.itemInset),
                  ModalHintFooter(
                    hints: [
                      ControllerHint(
                        button: 'B',
                        label: strings.text('Cancel'),
                      ),
                      ControllerHint(button: 'A', label: strings.text('OK')),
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
  });

  final SessionSwitchChoice choice;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      sessionSwitchProvider.select((state) => state?.selected == choice),
    );
    final style = context.style;
    final modal = style.modal;
    final destructive = choice == SessionSwitchChoice.close;

    return Padding(
      padding: modal.itemMargin,
      child: FocusFrame(
        active: highlighted,
        radius: style.radii.small,
        child: AnimatedContainer(
          duration: modal.animation,
          curve: Curves.easeOutCubic,
          height: modal.itemHeight,
          padding: modal.itemPadding,
          decoration: style.surfaces.menuRow(focused: highlighted),
          child: Row(
            children: [
              Icon(
                icon,
                color: destructive
                    ? style.colors.danger
                    : style.colors.onSurface,
                size: modal.itemIconSize,
              ),
              SizedBox(width: modal.itemIconGap),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.menuItem,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
