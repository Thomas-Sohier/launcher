// The rows of the Settings content pane and the value widgets they show.

import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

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
    final style = context.style;
    final metrics = style.settings;
    final description = isSelected && def.description != null
        ? context.launcher.strings.text(def.description!)
        : null;
    return Opacity(
      opacity: enabled ? 1 : metrics.disabledRowOpacity,
      child: Container(
        decoration: showRule ? style.surfaces.rowRule : null,
        padding: metrics.rowMargin,
        child: FocusFrame(
          active: isSelected,
          radius: style.radii.row,
          child: AnimatedContainer(
            duration: metrics.rowAnimation,
            constraints: BoxConstraints(minHeight: metrics.rowHeight),
            padding: metrics.rowPadding,
            decoration: style.surfaces.listRow(focused: isSelected),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.launcher.strings.text(def.label),
                        style: style.text.listItem,
                      ),
                      if (description != null)
                        Text(description, style: style.text.bodyMuted),
                    ],
                  ),
                ),
                if ((editValue, def.stepper) case (
                  final edited?,
                  final stepper?,
                ))
                  _Stepper(
                    value: edited,
                    stepper: stepper,
                    style: style.text.valueEdit,
                  )
                else
                  _RowValue(
                    def: def,
                    value: value,
                    view: view,
                    settings: settings,
                    isSelected: isSelected,
                  ),
                if (def.navigates)
                  Icon(
                    Icons.chevron_right_rounded,
                    size: metrics.navigateChevronSize,
                    color: style.colors.muted,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RowValue extends StatelessWidget {
  const _RowValue({
    required this.def,
    required this.value,
    required this.view,
    required this.settings,
    required this.isSelected,
  });
  final RowDef def;
  final String value;
  final SettingsView view;
  final Settings settings;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    if (def.toggle case final on?) {
      return _SwitchPill(on: on(view, settings));
    }
    final gap = SizedBox(width: style.settings.valuePartGap);
    final chevrons = (def.cycles || def.stepper != null) && def.isSelectable;
    // At rest a stepper shows faint chevrons: ←/→ set it once entered.
    final faint = def.stepper != null;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (def.level case final level?) ...[
          _LevelBar(fraction: level(settings)),
          gap,
        ],
        if (def.swatch case final swatch?) ...[
          _ColourDot(color: swatch(settings)),
          gap,
        ],
        if (def.preview case final preview?) ...[
          _TilePreview(ratio: preview(settings) ?? 16 / 9),
          gap,
        ],
        // The chevrons keep their room when the row is not focused, so the
        // value does not jump as the cursor moves.
        if (chevrons) _Chevron(left: true, shown: isSelected, faint: faint),
        Text(
          value,
          style: def.isSelectable ? style.text.value : style.text.valueReadOnly,
        ),
        if (chevrons) _Chevron(left: false, shown: isSelected, faint: faint),
      ],
    );
  }
}

/// A row value that walks through a list: the chevron marks it as a value
/// that changes in place, and lights up with the focus.
class _Chevron extends StatelessWidget {
  const _Chevron({required this.left, required this.shown, this.faint = false});
  final bool left;
  final bool shown;

  /// Stays visible, dimmed, while the row is not focused.
  final bool faint;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return Icon(
      left ? Icons.chevron_left_rounded : Icons.chevron_right_rounded,
      size: settings.valueChevronSize,
      color: settings.valueChevron(shown: shown, faint: faint),
    );
  }
}

/// An on/off setting: a pill that slides its knob instead of the On/Off text.
class _SwitchPill extends StatelessWidget {
  const _SwitchPill({required this.on});
  final bool on;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return AnimatedContainer(
      duration: settings.rowAnimation,
      width: settings.toggleWidth,
      height: settings.toggleHeight,
      padding: EdgeInsets.all(settings.toggleInset),
      alignment: on ? Alignment.centerRight : Alignment.centerLeft,
      decoration: settings.togglePill(on: on),
      child: Container(
        width: settings.toggleKnobSize,
        height: settings.toggleKnobSize,
        decoration: settings.toggleKnob(on: on),
      ),
    );
  }
}

/// The accent colour, shown with the name that goes with it.
class _ColourDot extends StatelessWidget {
  const _ColourDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return Container(
      width: settings.swatchSize,
      height: settings.swatchSize,
      decoration: settings.swatch(color),
    );
  }
}

/// A level, filled from the left (sound volume).
class _LevelBar extends StatelessWidget {
  const _LevelBar({required this.fraction});
  final double fraction;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return Container(
      width: settings.levelWidth,
      height: settings.levelHeight,
      alignment: Alignment.centerLeft,
      decoration: settings.levelTrack,
      child: FractionallySizedBox(
        widthFactor: fraction.clamp(0.0, 1.0),
        heightFactor: 1,
        child: DecoratedBox(decoration: settings.levelFill),
      ),
    );
  }
}

/// The tile shape, at the aspect ratio it sets.
class _TilePreview extends StatelessWidget {
  const _TilePreview({required this.ratio});
  final double ratio;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return Container(
      width: settings.previewHeight * ratio,
      height: settings.previewHeight,
      decoration: settings.previewOutline,
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.stepper,
    required this.style,
  });
  final int value;
  final RowStepper stepper;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    final size = (style.fontSize ?? 20) * 1.3;
    // Touching a chevron is ←/→ while the value is being set.
    Widget chevron(IconData icon, bool enabled) => Touchable(
      target: TouchKey(
        icon == Icons.chevron_left_rounded ? NavKey.left : NavKey.right,
      ),
      child: Icon(
        icon,
        size: size,
        color: settings.stepperChevron(enabled: enabled),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chevron(Icons.chevron_left_rounded, value > stepper.min),
        // Wide enough for the largest value, so the chevrons do not move.
        SizedBox(
          width: size * stepper.format(stepper.max).length * .5,
          child: Text(
            stepper.format(value),
            textAlign: TextAlign.center,
            style: style,
          ),
        ),
        chevron(Icons.chevron_right_rounded, value < stepper.max),
      ],
    );
  }
}
