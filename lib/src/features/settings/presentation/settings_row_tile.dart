// The standard drawing of a Settings row, by the look and kind its schema
// gives it.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';

class SettingRowTile extends StatelessWidget {
  const SettingRowTile({super.key, required this.row});

  final SettingsRowState row;

  @override
  Widget build(BuildContext context) {
    final control = _control(context);
    if (row.enabled) return control;
    return Opacity(
      opacity: context.style.settings.disabledRowOpacity,
      child: control,
    );
  }

  Widget _control(BuildContext context) {
    final def = row.def;
    final position = row.position;
    if (position != null) {
      return switch (def.look) {
        RowLook.swatches => AccentSwatchGrid(row: row),
        RowLook.slider => _slider(position),
        RowLook.segments
            when row.options.isNotEmpty &&
                row.options.length <= RowLook.maxSegments =>
          _segments(position),
        _ => _stepper(),
      };
    }
    // A dimmed row that neither opens nor runs anything stands for a switch.
    if (row.on ?? (def.action == null && !def.isSubMenu ? false : null)
        case final on? when def.value == null) {
      return ConsoleToggleRow(
        label: row.label,
        description: row.description,
        checked: on,
        focused: row.focused,
        disabledReason: row.disabledReason,
      );
    }
    if (row.def.isSelectable) {
      return ConsoleActionRow(
        label: row.label,
        icon: def.icon,
        description: row.description,
        trailingText: row.value,
        focused: row.focused,
        disabledReason: row.disabledReason,
      );
    }
    return _reading(context);
  }

  Widget _slider(int position) => ConsoleSliderCard(
    label: row.label,
    icon: row.def.icon,
    value: position.toDouble(),
    min: row.min.toDouble(),
    max: row.max.toDouble(),
    // Dimmed: the machine gave no level.
    displayValue: row.disabledReason == null ? row.value : '',
    focused: row.focused,
    disabledReason: row.disabledReason,
    onChanged: switch (row.onChanged) {
      final change? => (value) => change(
        ((value / row.step).round() * row.step).clamp(row.min, row.max),
      ),
      null => null,
    },
  );

  Widget _segments(int position) => ConsoleSegmentedControl<int>(
    label: row.label,
    value: position,
    valueLabel: row.value,
    focused: row.focused,
    disabledReason: row.disabledReason,
    options: [
      for (final (index, label) in row.options.indexed)
        ConsoleSegmentedOption(value: index, label: label),
    ],
    onChanged: row.onChanged,
  );

  Widget _stepper() => ConsoleStepperRow(
    label: row.label,
    description: row.description,
    valueText: row.value,
    focused: row.focused,
    disabledReason: row.disabledReason,
    onPrev: row.stepBy(-1),
    onNext: row.stepBy(1),
  );

  /// A line that only informs.
  Widget _reading(BuildContext context) {
    final style = context.style;
    return ConsoleCard(
      focused: row.focused,
      child: Row(
        children: [
          Expanded(child: Text(row.label, style: style.text.consoleRowLabel)),
          SizedBox(width: style.surfaces.consoleInlineGap),
          Flexible(
            child: Text(
              row.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: style.text.consoleRowDescription,
            ),
          ),
        ],
      ),
    );
  }
}
