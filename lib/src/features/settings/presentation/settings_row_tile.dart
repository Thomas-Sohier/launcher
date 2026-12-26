// Adapts a row of the Settings schema to the presentational console widgets of
// launcher_ui.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// One settings row rendered as a rounded console card: label, optional
/// description, and its control/value on the right.
class SettingRowTile extends StatelessWidget {
  const SettingRowTile({
    super.key,
    required this.def,
    required this.isSelected,
    required this.value,
    required this.on,
    required this.settings,
    required this.enabled,
    required this.showRule,
    this.editValue,
    this.onAccentSelected,
    this.onSliderChanged,
    this.onToggleTap,
    this.onStepDelta,
    this.onTileShapeChanged,
  });

  final RowDef def;
  final bool isSelected;
  final bool enabled;

  /// Kept for schema callers; console cards separate rows with spacing.
  final bool showRule;
  final String value;

  /// State of the switch; null shows [value] instead.
  final bool? on;
  final Settings settings;

  /// Editor position being set with the arrows, shown between chevrons that
  /// fade at the bounds; null when the row does not hold the focus.
  final int? editValue;

  final ValueChanged<Color>? onAccentSelected;
  final ValueChanged<double>? onSliderChanged;
  final VoidCallback? onToggleTap;
  final ValueChanged<int>? onStepDelta;
  final ValueChanged<double>? onTileShapeChanged;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final metrics = style.settings;
    final strings = context.launcher.strings;

    // Special iso-maquette rendering for Appearance swatch grid.
    if (def.label == 'Accent colour') {
      final previewAccent = switch ((editValue, def.editor)) {
        (final edited?, final editor?) => editor.write(settings, edited).accent,
        _ => settings.accent,
      };
      return AppearanceSwatchGrid(
        currentAccent: previewAccent,
        focused: isSelected,
        onSelect: onAccentSelected,
      );
    }

    // Special iso-maquette rendering for Interface size slider (85–125 %).
    if (def.label == 'Interface size') {
      final editor = def.editor;
      final sliderValue = switch ((editValue, editor)) {
        (final edited?, final editor?) =>
          (editor.write(settings, edited).uiScale * 100).roundToDouble(),
        _ => (settings.uiScale * 100).roundToDouble(),
      };
      final clamped = sliderValue.clamp(85.0, 125.0);
      return Padding(
        padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
        child: Opacity(
          opacity: enabled ? 1 : metrics.disabledRowOpacity,
          child: ConsoleSliderCard(
            label: strings.text(def.label),
            value: clamped,
            min: 85,
            max: 125,
            displayValue: '${sliderValue.round()} %',
            focused: isSelected,
            onChanged: onSliderChanged,
          ),
        ),
      );
    }

    // Special iso-maquette rendering for Effect volume slider (5–100 %).
    if (def.label == 'Effect volume') {
      final editor = def.editor;
      final sliderValue = switch ((editValue, editor)) {
        (final edited?, final editor?) =>
          (editor.write(settings, edited).sound.volume * 100).roundToDouble(),
        _ => (settings.sound.volume * 100).roundToDouble(),
      };
      final clamped = sliderValue.clamp(5.0, 100.0);
      return Padding(
        padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
        child: Opacity(
          opacity: enabled ? 1 : metrics.disabledRowOpacity,
          child: ConsoleSliderCard(
            label: strings.text(def.label),
            value: clamped,
            min: 5,
            displayValue: '${sliderValue.round()} %',
            focused: isSelected,
            onChanged: onSliderChanged,
          ),
        ),
      );
    }

    // Special iso-maquette rendering for Tile shape segmented control.
    if (def.label == 'Tile shape') {
      final ratio = switch ((editValue, def.editor)) {
        (final edited?, final editor?) =>
          editor.write(settings, edited).home.tileAspectRatio,
        _ => settings.home.tileAspectRatio,
      };
      final selectedShape = (ratio - 1.0).abs() < .1
          ? 'square'
          : ratio < 1.0
          ? 'portrait'
          : 'wide';
      return Padding(
        padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
        child: Opacity(
          opacity: enabled ? 1 : metrics.disabledRowOpacity,
          child: ConsoleSegmentedControl<String>(
            label: strings.text(def.label),
            value: selectedShape,
            focused: isSelected,
            options: [
              ConsoleSegmentedOption(
                value: 'square',
                label: strings.text('Square'),
              ),
              ConsoleSegmentedOption(
                value: 'portrait',
                label: strings.text('Portrait'),
              ),
              ConsoleSegmentedOption(
                value: 'wide',
                label: strings.text('Wide'),
              ),
            ],
            onChanged: onTileShapeChanged == null
                ? null
                : (shape) => onTileShapeChanged!(switch (shape) {
                    'square' => 1.0,
                    'portrait' => 3 / 4,
                    _ => 16 / 9,
                  }),
          ),
        ),
      );
    }

    // Iso-maquette ConsoleStepperRow for Home layout & grid density rows.
    if (def.editor != null &&
        (def.label == 'Folder organisation' ||
            def.label == 'Tile order' ||
            def.label == 'Tiles per row' ||
            def.label == 'Grid columns')) {
      final editor = def.editor!;
      final display = switch (editValue) {
        final edited? => editor.label(settings, edited, strings),
        null => value,
      };
      return Padding(
        padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
        child: Opacity(
          opacity: enabled ? 1 : metrics.disabledRowOpacity,
          child: ConsoleStepperRow(
            label: strings.text(def.label),
            description: def.description == null
                ? null
                : strings.text(def.description!),
            valueText: display,
            focused: isSelected,
            onPrev: onStepDelta == null ? null : () => onStepDelta!(-1),
            onNext: onStepDelta == null ? null : () => onStepDelta!(1),
          ),
        ),
      );
    }

    // Standard console toggle row for boolean settings.
    if (def.toggle != null && editValue == null && on != null) {
      return Padding(
        padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
        child: Opacity(
          opacity: enabled ? 1 : metrics.disabledRowOpacity,
          child: ConsoleToggleRow(
            label: strings.text(def.label),
            description: def.description == null
                ? null
                : strings.text(def.description!),
            checked: on!,
            focused: isSelected,
            onTap: onToggleTap,
          ),
        ),
      );
    }

    final description = def.description;
    final flexibleValue = def.opensKeyboard || def.navigates;

    return Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
      child: Opacity(
        opacity: enabled ? 1 : metrics.disabledRowOpacity,
        child: ConsoleCard(
          focused: isSelected,
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      strings.text(def.label),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleRowLabel,
                    ),
                    if (isSelected && description != null) ...[
                      SizedBox(height: surfaces.consoleSmallGap * .5),
                      Text(
                        strings.text(description),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleRowDescription,
                      ),
                    ],
                  ],
                ),
              ),
              SizedBox(width: surfaces.consoleInlineGap),
              if (flexibleValue)
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: _value(context),
                  ),
                )
              else
                _value(context),
              if (def.navigates) ...[
                SizedBox(width: surfaces.consoleSmallGap),
                Icon(
                  Icons.chevron_right_rounded,
                  size: surfaces.consoleChevronSize,
                  color: isSelected ? colors.onSurface : colors.muted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _value(BuildContext context) {
    final editor = def.editor;
    if ((editValue, editor) case (final edited?, final editor?)) {
      final strings = context.launcher.strings;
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
    if (on case final on?) return _ConsoleSwitchPill(on: on);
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

class _ConsoleSwitchPill extends StatelessWidget {
  const _ConsoleSwitchPill({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final surfaces = context.style.surfaces;
    return AnimatedContainer(
      duration: context.motion.medium,
      curve: context.motion.standard,
      width: surfaces.consoleToggleWidth,
      height: surfaces.consoleToggleHeight,
      padding: EdgeInsets.all(surfaces.consoleToggleInset),
      alignment: on ? Alignment.centerRight : Alignment.centerLeft,
      decoration: surfaces.consoleToggleTrack(
        on: on,
        height: surfaces.consoleToggleHeight,
      ),
      child: Container(
        width: surfaces.consoleToggleKnobSize,
        height: surfaces.consoleToggleKnobSize,
        decoration: surfaces.consoleToggleKnob(on: on),
      ),
    );
  }
}
