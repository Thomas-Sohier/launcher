// The toggle tiles of the quick menu (radios, controller sensors), and the one-line summary of the upper
// block while the advanced settings are open.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/quick_menu/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_reveal.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

/// The rows of one line as toggle tiles.
class QuickToggleTiles extends StatelessWidget {
  const QuickToggleTiles({super.key, required this.rows, required this.layout});

  final List<QuickRow> rows;

  /// What decides where the line sits, for [QuickReveal].
  final Object layout;

  @override
  Widget build(BuildContext context) {
    final modal = context.style.modal;
    final margin = modal.quickRowMargin;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        margin.left,
        modal.itemInset,
        margin.right,
        margin.bottom,
      ),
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
        duration: modal.animation,
        height: modal.tileHeight,
        decoration: style.surfaces.quickTile(on: on),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              quickIcons[row],
              color: on ? style.colors.accent : style.colors.muted,
              size: modal.itemIconSize,
            ),
            SizedBox(height: modal.tileLabelGap),
            Text(
              strings.text(quickRowLabels[row]!),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.chipLabel.copyWith(
                color: on ? style.colors.onSurface : style.colors.muted,
              ),
            ),
          ],
        ),
      ),
    );
    final onTouch = TouchInput.maybeOf(context);
    final semantics = Semantics(
      toggled: on,
      child: onTouch == null
          ? tile
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                if (!highlighted) onTouch(TouchItem(TouchArea.choice, row));
                onTouch(const TouchKey(NavKey.a));
              },
              child: tile,
            ),
    );
    return QuickReveal(
      active: highlighted,
      layout: (row, layout),
      child: semantics,
    );
  }
}

/// The upper block folded to one line; a tap goes back to it.
class QuickSummary extends ConsumerWidget {
  const QuickSummary({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:brightness, :volume) = ref.watch(
      quickSettingsProvider.select(
        (s) => (brightness: s.brightness, volume: s.volume),
      ),
    );
    final radios = ref.watch(connectivityProvider);
    final style = context.style;
    final modal = style.modal;
    Widget icon(IconData data, {bool on = false}) => Icon(
      data,
      color: on ? style.colors.accent : style.colors.muted,
      size: modal.summaryIconSize,
    );
    Widget level(IconData data, double value) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        icon(data),
        SizedBox(width: modal.tileLabelGap),
        Text(quickPercent(value), style: style.text.bodyMuted),
      ],
    );
    final children = [
      if (brightness case final v?) level(quickIcons[QuickRow.brightness]!, v),
      if (volume case final v?) level(quickIcons[QuickRow.volume]!, v),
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
        child: Row(
          children: [
            for (final (index, child) in children.indexed) ...[
              if (index > 0) SizedBox(width: modal.summaryGap),
              child,
            ],
          ],
        ),
      ),
    );
  }
}
