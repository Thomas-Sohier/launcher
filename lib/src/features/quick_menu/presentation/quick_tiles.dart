// Quick-toggle tile rows (radios 3-col, controller sensors 2-col) rendered
// with the shared Phase 1 ConsoleQuickTile widget, plus the folded summary bar.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_reveal.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// A horizontal row of [ConsoleQuickTile] widgets (e.g. Wi-Fi / Bluetooth /
/// Airplane mode in 3 columns, or Touchpad / Gyroscope in 2 columns).
class QuickToggleTiles extends StatelessWidget {
  const QuickToggleTiles({super.key, required this.rows, required this.layout});

  final List<QuickRow> rows;

  /// What decides where the line sits, for [QuickReveal].
  final Object layout;

  @override
  Widget build(BuildContext context) {
    final gap = context.style.surfaces.consoleRowGap;
    return Padding(
      padding: EdgeInsets.only(bottom: gap),
      child: Row(
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) SizedBox(width: gap),
            Expanded(
              child: _Tile(row: row, layout: layout),
            ),
          ],
        ],
      ),
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile({required this.row, required this.layout});

  final QuickRow row;
  final Object layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    final sensor = row.sensor;
    final airplane =
        ref.watch(connectivityProvider.select((r) => r.airplane)) ?? false;
    final rawOn =
        (sensor != null
            ? ref.watch(padSensorsProvider.select((all) => all[sensor]))
            : ref.watch(
                connectivityProvider.select(
                  (radios) => switch (row) {
                    QuickRow.wifi => radios.wifi,
                    QuickRow.bluetooth => radios.bluetooth,
                    _ => radios.airplane,
                  },
                ),
              )) ??
        false;
    final cutByAirplane =
        (row == QuickRow.wifi || row == QuickRow.bluetooth) && airplane;
    final isActive = rawOn && !cutByAirplane;
    final isDanger = row == QuickRow.airplane && rawOn;
    final strings = context.launcher.strings;
    final statusLabel = cutByAirplane
        ? strings.text('Cut')
        : isActive || isDanger
        ? strings.text('Active')
        : strings.text('Inactive');
    final iconData = switch (row) {
      QuickRow.wifi when !isActive => Icons.wifi_off_rounded,
      _ => quickIcons[row]!,
    };

    final tile = ConsoleQuickTile(
      icon: iconData,
      label: strings.text(quickRowLabels[row]!),
      statusLabel: statusLabel,
      active: isActive && !isDanger,
      danger: isDanger,
      focused: highlighted,
    );

    final semantics = Semantics(
      toggled: isActive || isDanger,
      child: Touchable(target: TouchItem(TouchArea.choice, row), child: tile),
    );
    return QuickReveal(
      active: highlighted,
      layout: (row, layout),
      child: semantics,
    );
  }
}

/// The upper block folded to one pill; a tap goes back to it.
class QuickSummary extends ConsumerWidget {
  const QuickSummary({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:brightness, :volume, :volumeMuted) = ref.watch(
      quickSettingsProvider.select(
        (s) => (
          brightness: s.brightness,
          volume: s.volume,
          volumeMuted: s.volumeMuted,
        ),
      ),
    );
    final radios = ref.watch(connectivityProvider);
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    Widget icon(IconData data, {bool on = false}) => Icon(
      data,
      color: on ? style.colors.accent : style.colors.muted,
      size: modal.summaryIconSize,
    );
    Widget level(IconData data, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon(data),
        SizedBox(width: modal.tileLabelGap),
        Text(text, style: style.text.bodyMuted),
      ],
    );
    final children = [
      if (brightness case final v?)
        level(quickIcons[QuickRow.brightness]!, quickPercent(v)),
      if (volume case final v?)
        level(
          volumeMuted ? Icons.volume_off_rounded : quickIcons[QuickRow.volume]!,
          volumeMuted ? strings.text('Muted') : quickPercent(v),
        ),
      if (radios.wifi case final on?) icon(quickIcons[QuickRow.wifi]!, on: on),
      if (radios.bluetooth case final on?)
        icon(quickIcons[QuickRow.bluetooth]!, on: on),
      if (radios.airplane ?? false)
        icon(quickIcons[QuickRow.airplane]!, on: true),
    ];
    return Touchable(
      target: TouchItem(
        TouchArea.choice,
        brightness != null ? QuickRow.brightness : QuickRow.volume,
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: style.surfaces.consoleRowGap),
        child: ConsoleCard(
          child: Row(
            children: [
              for (final (index, child) in children.indexed) ...[
                if (index > 0) SizedBox(width: modal.summaryGap),
                child,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
