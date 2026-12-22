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

  /// Editor position being set with the arrows, shown between chevrons that
  /// fade at the bounds; null when the row does not hold the focus.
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
      // A typed text can be long.
      flexibleValue: def.opensKeyboard,
      value: _pinned(context, _value(context)),
    );
  }

  /// [value], led by a pin when the option is in the quick menu.
  Widget _pinned(BuildContext context, Widget value) {
    if (!settings.quickPins.contains(def.option?.key)) return value;
    final style = context.style;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.push_pin_rounded,
          size: style.settings.swatchSize,
          color: style.colors.accent,
          semanticLabel: context.launcher.strings.text('In the quick menu'),
        ),
        SizedBox(width: style.settings.valuePartGap),
        value,
      ],
    );
  }

  Widget _value(BuildContext context) {
    final editor = def.editor;
    if ((editValue, editor) case (final edited?, final editor?)) {
      final strings = context.launcher.strings;
      // The illustration follows the value being set.
      final preview = editor.write(settings, edited);
      return ValueStepper(
        text: editor.label(settings, edited, strings),
        widestTexts: editor.labels(settings, strings),
        canDecrease: edited > editor.min(settings),
        canIncrease: edited < editor.max(settings),
        level: def.level?.call(preview),
        swatch: def.swatch?.call(preview),
        previewRatio: _previewRatio(preview),
      );
    }
    final missing = def.opensHelp(view.missingEnhancements);
    if (def.toggle case final on? when !missing) {
      return ToggleSwitch(on: on(view, settings));
    }
    return SettingValue(
      text: value,
      level: def.level?.call(settings),
      swatch: def.swatch?.call(settings),
      previewRatio: _previewRatio(settings),
      chevrons: editor != null,
      selected: isSelected,
      readOnly: !def.isSelectable,
    );
  }

  double? _previewRatio(Settings settings) => switch (def.preview) {
    final preview? => preview(settings) ?? 16 / 9,
    null => null,
  };
}
