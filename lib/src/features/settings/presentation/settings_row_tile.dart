// The standard drawing of a Settings row, by the look and kind its schema
// gives it.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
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
        RowLook.slider => _withForecast(context, _slider(position)),
        RowLook.segments
            when row.options.isNotEmpty &&
                row.options.length <= RowLook.maxSegments =>
          _segments(position),
        _ => _stepper(),
      };
    }
    // A dimmed row that neither opens nor runs anything stands for a switch.
    final on = def.value == null
        ? row.on ?? (def.action == null && !def.isSubMenu ? false : null)
        : null;
    if (on == null && !def.isSelectable) return _reading(context);
    return RowControl(
      label: row.label,
      description: row.description,
      icon: def.icon,
      on: on,
      trailingText: row.value,
      focused: row.focused,
      disabledReason: row.disabledReason,
    );
  }

  Widget _withForecast(BuildContext context, Widget slider) {
    if (row.forecast.isEmpty) return slider;
    final style = context.style;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        slider,
        SizedBox(height: style.surfaces.consoleSmallGap),
        Text(row.forecast, style: style.text.consoleRowDescription),
      ],
    );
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

  Widget _segments(int position) {
    final start = row.max - row.options.length + 1;
    return ConsoleSegmentedControl<int>(
      label: row.label,
      value: position,
      valueLabel: row.value,
      focused: row.focused,
      disabledReason: row.disabledReason,
      options: [
        for (final (index, label) in row.options.indexed)
          ConsoleSegmentedOption(value: start + index, label: label),
      ],
      onChanged: row.onChanged,
    );
  }

  Widget _stepper() => RowControl(
    label: row.label,
    description: row.description,
    step: (value: row.value, onPrev: row.stepBy(-1), onNext: row.stepBy(1)),
    focused: row.focused,
    disabledReason: row.disabledReason,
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

/// A stepper, a switch or an action line: the one place picking its widget,
/// for the rows of the schema and for those of an application.
class RowControl extends StatelessWidget {
  const RowControl({
    super.key,
    required this.label,
    this.description,
    this.icon,
    this.step,
    this.on,
    this.trailingText,
    this.destructive = false,
    this.focused = false,
    this.disabledReason,
  });

  final String label;
  final String? description;
  final IconData? icon;

  /// A value walked with ←/→; its callbacks are null at a bound.
  final ({String value, VoidCallback? onPrev, VoidCallback? onNext})? step;

  /// State of a switch. Neither this nor [step]: an action.
  final bool? on;
  final String? trailingText;
  final bool destructive;
  final bool focused;
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    if (step case final step?) {
      return ConsoleStepperRow(
        label: label,
        description: description,
        valueText: step.value,
        focused: focused,
        disabledReason: disabledReason,
        onPrev: step.onPrev,
        onNext: step.onNext,
      );
    }
    if (on case final on?) {
      return ConsoleToggleRow(
        label: label,
        description: description,
        checked: on,
        focused: focused,
        disabledReason: disabledReason,
      );
    }
    return ConsoleActionRow(
      label: label,
      icon: icon,
      description: description,
      trailingText: trailingText,
      destructive: destructive,
      focused: focused,
      disabledReason: disabledReason,
    );
  }
}

/// A control touched at [row] takes the cursor there before changing anything.
/// False while the cursor is held elsewhere (value being set, button being
/// learned).
bool claimSettingsRow(WidgetRef ref, int row) {
  final nav = ref.read(settingsNavProvider);
  final notifier = ref.read(settingsNavProvider.notifier);
  switch (nav.activity) {
    case Browsing():
      notifier.selectRow(row);
    case EditingValue() when nav.rowIndex == row:
      notifier.stopEditing();
    case EditingValue() || LearningButton():
      return false;
  }
  return true;
}
