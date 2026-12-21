// Quick menu: a console-style panel on the right edge. Same language as the
// Guide dialogs (graphite panel, shared focus frame, button hints); the rows
// are sliders (brightness, volume, TDP) and a profile picker. A row the
// system cannot drive is greyed out and says so.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_settings_port.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';
import 'package:switch_launcher/src/shared/widgets/rule.dart';

class QuickMenu extends ConsumerWidget {
  const QuickMenu({super.key});

  static const _icons = <QuickRow, IconData>{
    QuickRow.brightness: Icons.light_mode_rounded,
    QuickRow.volume: Icons.volume_up_rounded,
    QuickRow.performance: Icons.speed_rounded,
    QuickRow.tdp: Icons.memory_rounded,
  };

  static const _labels = <QuickRow, String>{
    QuickRow.brightness: 'Brightness',
    QuickRow.volume: 'Volume',
    QuickRow.performance: 'Performance profile',
    QuickRow.tdp: 'Power limit (TDP)',
  };

  static const _profileLabels = <String, String>{
    'low-power': 'Low power',
    'balanced': 'Balanced',
    'performance': 'Performance',
    'custom': 'Custom',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(quickMenuProvider) == null) return const SizedBox.shrink();
    final settings = ref.watch(quickSettingsProvider);
    return LauncherStyleScope.modal(
      child: Builder(builder: (context) => _panel(context, settings)),
    );
  }

  Widget _panel(BuildContext context, QuickSettings settings) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;

    String valueOf(QuickRow row) => switch (row) {
      QuickRow.brightness => '${((settings.brightness ?? 0) * 100).round()} %',
      QuickRow.volume => '${((settings.volume ?? 0) * 100).round()} %',
      QuickRow.performance => strings.text(
        _profileLabels[settings.profile] ?? settings.profile ?? '',
      ),
      QuickRow.tdp => '${settings.tdp?.current ?? 0} W',
    };

    double? fractionOf(QuickRow row) => switch (row) {
      QuickRow.brightness => settings.brightness,
      QuickRow.volume => settings.volume,
      QuickRow.tdp =>
        settings.tdp == null || settings.tdp!.max == settings.tdp!.min
            ? null
            : (settings.tdp!.current - settings.tdp!.min) /
                  (settings.tdp!.max - settings.tdp!.min),
      QuickRow.performance => null,
    };

    return ColoredBox(
      color: style.colors.scrim,
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: modal.sidePanelWidth,
          height: double.infinity,
          decoration: style.surfaces.sidePanel,
          child: Column(
            children: [
              Padding(
                padding: modal.headerPadding,
                child: Row(
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      color: style.colors.accent,
                      size: modal.headerIconSize,
                    ),
                    SizedBox(width: modal.headerIconGap),
                    Expanded(
                      child: Text(
                        strings.text('Quick settings'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.dialogTitle,
                      ),
                    ),
                  ],
                ),
              ),
              const Rule(),
              SizedBox(height: modal.itemInset),
              for (final row in QuickRow.values)
                _QuickItem(
                  row: row,
                  icon: _icons[row]!,
                  label: strings.text(_labels[row]!),
                  value: rowEnabled(row, settings)
                      ? valueOf(row)
                      : strings.text('Unavailable'),
                  fraction: fractionOf(row),
                  enabled: rowEnabled(row, settings),
                ),
              const Spacer(),
              ModalHintFooter(
                hints: [
                  ControllerHint(button: 'B', label: strings.text('Back')),
                  ControllerHint(button: '◀ ▶', label: strings.text('Adjust')),
                ],
              ),
              SizedBox(height: modal.itemInset),
            ],
          ),
        ),
      ),
    );
  }
}

class _QuickItem extends ConsumerWidget {
  const _QuickItem({
    required this.row,
    required this.icon,
    required this.label,
    required this.value,
    required this.fraction,
    required this.enabled,
  });

  final QuickRow row;
  final IconData icon;
  final String label;
  final String value;
  final double? fraction;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    final style = context.style;
    final modal = style.modal;
    final base = enabled
        ? style.colors.onSurface
        : style.colors.onSurfaceDisabled;

    final item = Padding(
      padding: modal.itemMargin,
      child: FocusFrame(
        active: highlighted && enabled,
        radius: style.radii.small,
        child: AnimatedContainer(
          duration: modal.animation,
          curve: Curves.easeOutCubic,
          padding: modal.itemPaddingTall,
          decoration: style.surfaces.menuRow(focused: highlighted && enabled),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: base, size: modal.itemIconSize),
                  SizedBox(width: modal.itemIconGap),
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.menuItem.copyWith(color: base),
                    ),
                  ),
                  Text(
                    value,
                    style: style.text.menuItemValue.copyWith(color: base),
                  ),
                ],
              ),
              if (fraction != null && enabled) ...[
                SizedBox(height: modal.sliderGap),
                ClipRRect(
                  borderRadius: style.radii.borderSmall,
                  child: LinearProgressIndicator(
                    value: fraction!.clamp(0.0, 1.0),
                    minHeight: modal.sliderHeight,
                    color: style.colors.accent,
                    backgroundColor: style.colors.divider,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    // Touch: a first tap selects the row; on the selected row the left half
    // is ← and the right half →, like the D-pad on the value.
    final onTouch = TouchInput.maybeOf(context);
    if (onTouch == null || !enabled) return item;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        if (!highlighted) {
          onTouch(TouchItem(TouchArea.choice, row));
          return;
        }
        final width = context.size?.width ?? 0;
        onTouch(
          TouchKey(
            details.localPosition.dx < width / 2 ? NavKey.left : NavKey.right,
          ),
        );
      },
      child: item,
    );
  }
}
