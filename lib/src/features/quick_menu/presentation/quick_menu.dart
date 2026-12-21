// Quick menu: a console-style panel on the right edge. Same language as the
// Guide dialogs (graphite panel, shared focus frame, button hints); the rows
// are sliders (brightness, volume, TDP) and a profile picker. A row the
// system cannot drive is greyed out and says so.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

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
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final tokens = theme.overlay;
    final scale =
        tokens.scaleFor(MediaQuery.sizeOf(context).height) * scope.uiScale;
    final settings = ref.watch(quickSettingsProvider);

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
      color: theme.overlayScrim,
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          width: tokens.panelWidth * scale * 1.15,
          height: double.infinity,
          decoration: BoxDecoration(
            color: tokens.panel,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: .45),
                blurRadius: 40 * scale,
              ),
            ],
          ),
          child: Column(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.headerHorizontalPadding * scale,
                  vertical: tokens.headerVerticalPadding * scale,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      color: theme.accent,
                      size: tokens.itemIconSize * scale * 1.6,
                    ),
                    SizedBox(width: tokens.itemHorizontalPadding * scale * .6),
                    Expanded(
                      child: Text(
                        strings.text('Quick settings'),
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
              SizedBox(height: tokens.itemInset * scale),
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
                  scale: scale,
                ),
              const Spacer(),
              ModalHintFooter(
                unit: scale,
                hints: [
                  ControllerHint(
                    button: 'B',
                    label: strings.text('Back'),
                    unit: scale,
                  ),
                  ControllerHint(
                    button: '◀ ▶',
                    label: strings.text('Adjust'),
                    unit: scale,
                  ),
                ],
              ),
              SizedBox(height: tokens.itemInset * scale),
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
    required this.scale,
  });

  final QuickRow row;
  final IconData icon;
  final String label;
  final String value;
  final double? fraction;
  final bool enabled;
  final double scale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    final theme = context.launcher.theme;
    final tokens = theme.overlay;
    final base = enabled
        ? theme.onSurface
        : theme.onSurface.withValues(alpha: .35);

    final item = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.itemInset * scale,
        vertical: tokens.itemInset * scale * .3,
      ),
      child: FocusFrame(
        active: highlighted && enabled,
        unit: scale,
        radius: 4 * scale,
        child: AnimatedContainer(
          duration: tokens.animation,
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(
            horizontal: tokens.itemHorizontalPadding * scale,
            vertical: tokens.itemInset * scale,
          ),
          decoration: BoxDecoration(
            color: highlighted && enabled
                ? tokens.focusedFill
                : Colors.transparent,
            borderRadius: BorderRadius.circular(4 * scale),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: base, size: tokens.itemIconSize * scale),
                  SizedBox(width: tokens.itemHorizontalPadding * scale * .7),
                  Expanded(
                    child: Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: theme.scaledTextStyle(
                        theme.material.textTheme.titleLarge,
                        scale,
                        base,
                        weight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    value,
                    style: theme.scaledTextStyle(
                      theme.material.textTheme.titleMedium,
                      scale,
                      base,
                    ),
                  ),
                ],
              ),
              if (fraction != null && enabled) ...[
                SizedBox(height: 10 * scale),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4 * scale),
                  child: LinearProgressIndicator(
                    value: fraction!.clamp(0.0, 1.0),
                    minHeight: 8 * scale,
                    color: theme.accent,
                    backgroundColor: theme.divider,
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
