// Compact 1-line toggle pills of the quick menu (radios, controller sensors),
// and the folded one-line summary pill while Advanced settings are open.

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

/// The rows of one line as compact 1-line toggle pills.
class QuickToggleTiles extends StatelessWidget {
  const QuickToggleTiles({super.key, required this.rows, required this.layout});

  final List<QuickRow> rows;

  /// What decides where the line sits, for [QuickReveal].
  final Object layout;

  @override
  Widget build(BuildContext context) {
    final modal = context.style.modal;
    return Padding(
      padding: modal.quickRowMargin,
      child: Row(
        children: [
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) SizedBox(width: modal.tileGap),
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
    final on =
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
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final tile = FocusFrame(
      active: highlighted,
      radius: style.radii.small,
      child: AnimatedContainer(
        duration: context.motion.fast,
        height: modal.tileHeight,
        padding: modal.tilePadding,
        decoration: style.surfaces.quickTile(on: on),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              quickIcons[row],
              color: on ? style.colors.accent : style.colors.muted,
              size: modal.tileIconSize,
            ),
            SizedBox(width: modal.tileLabelGap),
            Flexible(
              child: Text(
                strings.text(quickRowLabels[row]!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.chipLabel.copyWith(
                  color: on ? style.colors.onSurface : style.colors.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final semantics = Semantics(
      toggled: on,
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
        padding: modal.summaryPadding,
        child: Container(
          padding: modal.summaryPillPadding,
          decoration: style.surfaces.quickSummaryPill,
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
