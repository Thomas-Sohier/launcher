// The value widgets a settings row shows.

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/theme/launcher_ui_scope.dart';
import 'package:launcher_ui/src/theme/lucide_icons.dart';
import 'package:launcher_ui/src/touch/touch_input.dart';
import 'package:launcher_ui/src/widgets/content_switcher.dart';
import 'package:material_ui/material_ui.dart';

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

  /// The arrows change the value once the row is entered: dimmed chevrons
  /// frame it, lit while the row is selected.
  final bool chevrons;
  final bool selected;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ..._illustration(context, level, swatch, previewRatio),
        if (chevrons) _Chevron(left: true, lit: selected),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: readOnly ? style.text.valueReadOnly : style.text.value,
          ),
        ),
        if (chevrons) _Chevron(left: false, lit: selected),
      ],
    );
  }
}

/// What illustrates a value, before its chevrons.
List<Widget> _illustration(
  BuildContext context,
  double? level,
  Color? swatch,
  double? previewRatio,
) {
  final gap = SizedBox(width: context.style.settings.valuePartGap);
  return [
    if (level != null) ...[LevelBar(fraction: level), gap],
    if (swatch != null) ...[ColourSwatch(color: swatch), gap],
    if (previewRatio != null) ...[ShapePreview(ratio: previewRatio), gap],
  ];
}

/// Marks a row value that the arrows change once the row is entered.
class _Chevron extends StatelessWidget {
  const _Chevron({required this.left, required this.lit});
  final bool left;
  final bool lit;

  @override
  Widget build(BuildContext context) {
    final settings = context.style.settings;
    return Icon(
      left ? LucideIcons.chevronLeft : LucideIcons.chevronRight,
      size: settings.valueChevronSize,
      color: settings.valueChevron(lit: lit),
    );
  }
}

/// An on/off setting: a pill that slides its knob instead of the On/Off text.
class ToggleSwitch extends StatelessWidget {
  const ToggleSwitch({
    super.key,
    required this.on,
    this.compact = false,
    this.disabled = false,
  });

  final bool on;
  final bool compact;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    if (compact) {
      final modal = style.modal;
      return AnimatedContainer(
        duration: context.motion.medium,
        curve: context.motion.standard,
        width: modal.quickToggleWidth,
        height: modal.quickToggleHeight,
        padding: EdgeInsets.all(modal.quickToggleInset),
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        decoration: style.surfaces.quickTogglePill(
          on: on,
          height: modal.quickToggleHeight,
          disabled: disabled,
        ),
        child: Container(
          width: modal.quickToggleKnobSize,
          height: modal.quickToggleKnobSize,
          decoration: style.surfaces.quickToggleKnob(
            on: on,
            disabled: disabled,
          ),
        ),
      );
    }
    final settings = style.settings;
    return AnimatedContainer(
      duration: context.motion.medium,
      curve: context.motion.standard,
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
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: fraction.clamp(0.0, 1.0)),
        duration: context.motion.medium,
        curve: context.motion.standard,
        builder: (context, width, child) => FractionallySizedBox(
          widthFactor: width,
          heightFactor: 1,
          child: child,
        ),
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
    required this.widestTexts,
    required this.canDecrease,
    required this.canIncrease,
    this.level,
    this.swatch,
    this.previewRatio,
  });

  final String text;

  /// Texts the value can take: the room of the widest one is kept, so nothing
  /// moves while the value changes.
  final List<String> widestTexts;
  final bool canDecrease;
  final bool canIncrease;

  /// As on [SettingValue], following the value being set.
  final double? level;
  final Color? swatch;
  final double? previewRatio;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final textStyle = style.text.valueEdit;
    final size = style.settings.valueChevronSize;
    Widget chevron(IconData icon, NavKey key, {required bool enabled}) =>
        Touchable(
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
        ..._illustration(context, level, swatch, previewRatio),
        chevron(LucideIcons.chevronLeft, NavKey.left, enabled: canDecrease),
        ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: style.settings.stepperTextMinWidth,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (final widest in widestTexts)
                Visibility(
                  visible: false,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: Text(widest, style: textStyle),
                ),
              // Comes in from the side of the arrow that changed it.
              ContentSwitcher(
                value: text,
                axis: Axis.horizontal,
                direction:
                    LauncherUiScope.of(context).feedback?.lastKey == NavKey.left
                    ? -1
                    : 1,
                from: context.motion.switchFromSubtle,
                child: Text(text, style: textStyle),
              ),
            ],
          ),
        ),
        chevron(LucideIcons.chevronRight, NavKey.right, enabled: canIncrease),
      ],
    );
  }
}
