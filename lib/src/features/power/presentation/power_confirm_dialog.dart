// Layer 5 — the "restart / power off?" prompt.
//
// Same dialog language as the Power menu it comes from: graphite panel over a
// dark scrim, a ruled list whose focused row wears the shared pulsing focus
// frame, and the button hints inside the panel. Cancel is the default row, so
// a double press of A cannot take the machine down.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/power/application/power_menu_provider.dart';
import 'package:switch_launcher/src/features/power/models/power_confirm_state.dart';
import 'package:switch_launcher/src/features/power/presentation/power_menu.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class PowerConfirmDialog extends ConsumerWidget {
  const PowerConfirmDialog({super.key});

  static const _icons = <PowerConfirmChoice, IconData>{
    PowerConfirmChoice.cancel: Icons.undo_rounded,
    PowerConfirmChoice.confirm: Icons.power_settings_new_rounded,
  };

  static const _cancelLabel = 'Cancel';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(powerConfirmProvider);
    if (state == null) return const SizedBox.shrink();
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final tokens = theme.overlay;
    final scale =
        tokens.scaleFor(MediaQuery.sizeOf(context).height) * scope.uiScale;
    final action = strings.text(state.isPowerOff ? 'Power off' : 'Restart');

    return ColoredBox(
      color: theme.overlayScrim,
      child: Center(
        child: Container(
          key: const ValueKey('power-confirm-dialog'),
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
                      color: PowerMenu.dangerColour,
                      size: tokens.itemIconSize * scale * 1.6,
                    ),
                    SizedBox(width: tokens.itemHorizontalPadding * scale * .6),
                    Expanded(
                      child: Text(
                        strings.labelled('Confirm', action),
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
                  strings.text(
                    state.isPowerOff
                        ? 'The machine will shut down. The launcher follows.'
                        : 'The machine will restart. The launcher follows.',
                  ),
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.bodyLarge,
                    scale,
                    theme.muted,
                  ),
                ),
              ),
              for (final choice in PowerConfirmChoice.values)
                Touchable(
                  target: TouchItem(TouchArea.choice, choice),
                  child: _PowerConfirmItem(
                    choice: choice,
                    // The confirm row names the action: "Yes, restart" beats a
                    // bare "Yes" when the panel is read from the couch.
                    label: strings.text(
                      choice == PowerConfirmChoice.confirm
                          ? state.isPowerOff
                                ? 'Yes, shut down'
                                : 'Yes, restart'
                          : _cancelLabel,
                    ),
                    icon: _icons[choice] ?? Icons.circle_outlined,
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
      ),
    );
  }
}

class _PowerConfirmItem extends ConsumerWidget {
  const _PowerConfirmItem({
    required this.choice,
    required this.label,
    required this.icon,
    required this.scale,
  });

  final PowerConfirmChoice choice;
  final String label;
  final IconData icon;
  final double scale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      powerConfirmProvider.select((state) => state?.selected == choice),
    );
    final theme = context.launcher.theme;
    final tokens = theme.overlay;
    final destructive = choice == PowerConfirmChoice.confirm;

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
                color: destructive ? PowerMenu.dangerColour : theme.onSurface,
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
