// The lines of quick tiles: radios, comfort and controller sensors.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/connectivity/application/connectivity_provider.dart';
import 'package:switch_launcher/src/features/pad_sensors/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_reveal.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_port.dart';
import 'package:switch_launcher/src/features/system_toggles/application/system_toggles_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class QuickToggleTiles extends StatelessWidget {
  const QuickToggleTiles({super.key, required this.rows, required this.layout});

  final List<QuickRow> rows;

  /// What decides where the line sits, for [QuickReveal].
  final Object layout;

  @override
  Widget build(BuildContext context) {
    final gap = context.style.surfaces.consoleRowGap;
    return Row(
      children: [
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) SizedBox(width: gap),
          Expanded(
            child: _Tile(row: row, layout: layout),
          ),
        ],
      ],
    );
  }
}

class _Tile extends ConsumerWidget {
  const _Tile({required this.row, required this.layout});

  final QuickRow row;
  final Object layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final focused = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    final strings = context.launcher.strings;
    final reason = ref.watch(
      quickRowViewProvider((row, strings)).select((view) => view.reason),
    );
    final airplane =
        ref.watch(connectivityProvider.select((r) => r.airplane)) ?? false;
    final bool set;
    if (row.systemToggle case final toggle?) {
      set = ref.watch(
        systemTogglesProvider.select(
          (all) => switch (all[toggle]) {
            ToggleReady(:final on) => on,
            _ => false,
          },
        ),
      );
    } else if (row.sensor case final sensor?) {
      set = ref.watch(padSensorsProvider.select((all) => all[sensor])) ?? false;
    } else {
      set =
          ref.watch(
            connectivityProvider.select(
              (radios) => switch (row) {
                QuickRow.wifi => radios.wifi,
                QuickRow.bluetooth => radios.bluetooth,
                _ => radios.airplane,
              },
            ),
          ) ??
          false;
    }
    final cut = airplane && (row == QuickRow.wifi || row == QuickRow.bluetooth);
    final on = set && !cut;
    return QuickReveal(
      active: focused,
      layout: (row, layout),
      child: Semantics(
        toggled: on,
        child: Touchable(
          target: TouchItem(TouchArea.choice, row),
          child: ConsoleQuickTile(
            icon: switch (row) {
              QuickRow.wifi when !on => LucideIcons.wifiOff,
              QuickRow.microphone when !on => LucideIcons.micOff,
              _ => quickIcons[row]!,
            },
            label: strings.text(quickRowLabels[row]!),
            statusLabel: cut
                ? strings.text('Cut')
                : on
                ? strings.text('Active')
                : row == QuickRow.microphone
                ? strings.microphoneMuted
                : strings.text('Inactive'),
            active: on,
            focused: focused,
            disabledReason: reason,
          ),
        ),
      ),
    );
  }
}
