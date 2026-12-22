// Adapts a row of the Settings schema to the presentational widgets of
// launcher_ui.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// One settings row: label, description when focused, and its value.
class SettingRowTile extends StatelessWidget {
  const SettingRowTile({
    super.key,
    required this.def,
    required this.isSelected,
    required this.value,
    required this.view,
    required this.settings,
    required this.enabled,
    required this.showRule,
    this.editValue,
  });
  final RowDef def;
  final bool isSelected;
  final bool enabled;

  /// Hairline under the row; left out before a section heading and at the
  /// end of the list.
  final bool showRule;
  final String value;
  final SettingsView view;
  final Settings settings;

  /// Value being set with the arrows, shown between chevrons that fade at
  /// the bounds; null when the row does not hold the focus.
  final int? editValue;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final description = def.description;
    return SettingRow(
      label: strings.text(def.label),
      description: isSelected && description != null
          ? strings.text(description)
          : null,
      selected: isSelected,
      enabled: enabled,
      showRule: showRule,
      navigates: def.navigates,
      value: _value(),
    );
  }

  Widget _value() {
    if ((editValue, def.stepper) case (final edited?, final stepper?)) {
      return ValueStepper(
        text: stepper.format(edited),
        widestText: stepper.format(stepper.max),
        canDecrease: edited > stepper.min,
        canIncrease: edited < stepper.max,
      );
    }
    if (def.toggle case final on?) {
      return ToggleSwitch(on: on(view, settings));
    }
    return SettingValue(
      text: value,
      level: def.level?.call(settings),
      swatch: def.swatch?.call(settings),
      previewRatio: switch (def.preview) {
        final preview? => preview(settings) ?? 16 / 9,
        null => null,
      },
      chevrons: (def.cycles || def.stepper != null) && def.isSelectable,
      // At rest a stepper shows faint chevrons: ←/→ set it once entered.
      faintChevrons: def.stepper != null,
      selected: isSelected,
      readOnly: !def.isSelectable,
    );
  }
}
