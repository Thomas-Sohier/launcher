// The value widgets a settings row shows.

import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/launcher_style.dart';
import '../touch/touch_input.dart';

/// A value at rest: its text, preceded by what illustrates it (level, colour,
/// shape) and framed by chevrons when the arrows change it.
class SettingValue extends StatelessWidget {
  const SettingValue({
    super.key,
    required this.text,
    this.level,
    this.swatch,
    this.previewRatio,
    this.chevrons = false,
    this.faintChevrons = false,
    this.selected = false,
    this.readOnly = false,
  });

  final String text;

  /// Fill of a [LevelBar], 0..1.
  final double? level;

  /// Colour of a [ColourSwatch].
  final Color? swatch;

  /// Aspect ratio of a [ShapePreview].
  final double? previewRatio;

  /// The value changes in place.
  final bool chevrons;

  /// The chevrons stay visible, dimmed, while the row is not selected.
  final bool faintChevrons;
  final bool selected;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final gap = SizedBox(width: style.settings.valuePartGap);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (level case final level?) ...[LevelBar(fraction: level), gap],
        if (swatch case final swatch?) ...[ColourSwatch(color: swatch), gap],
        if (previewRatio case final ratio?) ...[
          ShapePreview(ratio: ratio),
          gap,
        ],
        // The chevrons keep their room when the row is not focused, so the
        // value does not jump as the cursor moves.
        if (chevrons)
          _Chevron(left: true, shown: selected, faint: faintChevrons),
        Text(
          text,
          style: readOnly ? style.text.valueReadOnly : style.text.value,
        ),
        if (chevrons)
          _Chevron(left: false, shown: selected, faint: faintChevrons),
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
class ToggleSwitch extends StatelessWidget {
  const ToggleSwitch({super.key, required this.on});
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

/// A round sample of a colour, shown with the name that goes with it.
class ColourSwatch extends StatelessWidget {
  const ColourSwatch({super.key, required this.color});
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
class LevelBar extends StatelessWidget {
  const LevelBar({super.key, required this.fraction});

  /// 0..1, clamped.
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

/// A tile shape, at the aspect ratio it sets.
class ShapePreview extends StatelessWidget {
  const ShapePreview({super.key, required this.ratio});

  /// Width over height.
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

/// A value being set with the arrows, between chevrons that fade at the
/// bounds. Touching a chevron is ←/→.
class ValueStepper extends StatelessWidget {
  const ValueStepper({
    super.key,
    required this.text,
    required this.widestText,
    required this.canDecrease,
    required this.canIncrease,
  });

  final String text;

  /// Text of the largest value: the room kept, so the chevrons do not move.
  final String widestText;
  final bool canDecrease;
  final bool canIncrease;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final textStyle = style.text.valueEdit;
    final size = (textStyle.fontSize ?? 20) * 1.3;
    Widget chevron(IconData icon, NavKey key, bool enabled) => Touchable(
      target: TouchKey(key),
      child: Icon(
        icon,
        size: size,
        color: style.settings.stepperChevron(enabled: enabled),
      ),
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chevron(Icons.chevron_left_rounded, NavKey.left, canDecrease),
        SizedBox(
          width: size * widestText.length * .5,
          child: Text(text, textAlign: TextAlign.center, style: textStyle),
        ),
        chevron(Icons.chevron_right_rounded, NavKey.right, canIncrease),
      ],
    );
  }
}
