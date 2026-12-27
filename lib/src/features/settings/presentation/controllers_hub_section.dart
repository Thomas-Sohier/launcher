// Settings › Controllers: the detected controllers above the rows of the
// schema, and the way to the full screen page in the accent.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/models/detected_controllers.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controller_summary.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_row_tile.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class ControllersHubSection extends StatelessWidget {
  const ControllersHubSection({super.key});

  @override
  Widget build(BuildContext context) => SettingsRows(
    before: const {
      SettingsRowId.connectedControllers: _DetectedControllersCard(),
    },
    builders: {
      SettingsRowId.connectedControllers: (context, row) =>
          _ManagerButton(row: row),
      SettingsRowId.virtualController: (context, row) =>
          _VirtualController(row: row),
    },
  );
}

class _DetectedControllersCard extends ConsumerWidget {
  const _DetectedControllersCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = SettingsRowsScope.of(context).preview;
    final (detected, bluetooth) = preview != null
        ? (preview.view.machine.controllers, preview.view.bluetooth)
        : ref.watch(
            settingsViewProvider.select(
              (v) => (v.machine.controllers, v.bluetooth),
            ),
          );
    final strings = context.launcher.strings;
    final style = context.style;
    final lines = _lines(detected, bluetooth, strings);
    return DecoratedBox(
      decoration: style.surfaces.consoleGroupCard(focused: false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (lines.isEmpty)
            Padding(
              padding: style.controllers.summaryPadding,
              child: Text(
                strings.text('No controllers detected'),
                style: style.text.consoleRowDescription,
              ),
            ),
          for (final (index, line) in lines.indexed) ...[
            if (index > 0) const Rule(),
            Padding(
              padding: style.controllers.summaryPadding,
              child: Row(
                children: [
                  const ControllerIconSquare(),
                  SizedBox(width: style.controllers.iconGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          line.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.bluetoothName,
                        ),
                        if (line.facts.isNotEmpty) FactsLine(line.facts),
                      ],
                    ),
                  ),
                  SizedBox(width: style.controllers.iconGap),
                  Text(line.charge, style: style.text.activityTime),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  static List<({String name, List<String> facts, String charge})> _lines(
    DetectedControllers detected,
    BluetoothState bluetooth,
    AppStrings strings,
  ) {
    final items = buildControllersItems(
      devices: detected.devices,
      bluetooth: bluetooth,
      unmatchedBatteries: detected.unmatchedBatteries,
    ).whereType<ConnectedControllerItem>().toList();
    final grouped = {for (final item in items) ...item.detachableBatteries};
    String charge(ControllerBattery battery) =>
        chargeLabel(battery, strings) ?? '';
    return [
      for (final item in items)
        (
          name: item.device.name,
          facts: controllerFacts(item, strings),
          charge: item.detachableBatteries.isEmpty
              ? switch (controllerBattery(item, detected.batteries)) {
                  final battery? => charge(battery),
                  null => '',
                }
              : [
                  for (final half in item.detachableBatteries)
                    if (chargeLabel(half, strings) case final charge?)
                      strings.controllerHalf(
                        left: isLeftHalf(half),
                        charge: charge,
                      ),
                ].join(' · '),
        ),
      for (final battery in detected.unmatchedBatteries)
        if (!grouped.contains(battery))
          (name: battery.name, facts: const [], charge: charge(battery)),
    ];
  }
}

/// Opens the full screen page.
class _ManagerButton extends StatelessWidget {
  const _ManagerButton({required this.row});

  final SettingsRowState row;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return ConsoleCard(
      focused: row.focused,
      active: true,
      padding: style.controllers.summaryPadding,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(row.label, style: style.text.bluetoothName),
                if (row.description case final description?)
                  Text(
                    description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowDescription.copyWith(
                      color: style.colors.accentCardText,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(width: style.surfaces.consoleInlineGap),
          Icon(
            LucideIcons.chevronRight,
            size: style.surfaces.consoleChevronSize,
            color: style.colors.accent,
          ),
        ],
      ),
    );
  }
}

/// The choice, over what it changes.
class _VirtualController extends StatelessWidget {
  const _VirtualController({required this.row});

  final SettingsRowState row;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingRowTile(row: row),
        SizedBox(height: style.surfaces.consoleRowGap),
        Padding(
          padding: style.controllers.footnotePadding,
          child: Text(
            row.description ?? '',
            style: style.text.consoleFooterNote,
          ),
        ),
      ],
    );
  }
}
