// Atomic console presentation widgets matching the Bazzite UI handoff.
//
// Pure presentation only: no Riverpod, no app imports. Every colour, radius,
// decoration, spacing and animation duration comes from `context.style` and
// `context.motion`.

import 'dart:math' as math;

import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/theme/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Sentence-case muted section header (`11 px`, w600, subtle tracking).
class ConsoleSectionLabel extends StatelessWidget {
  const ConsoleSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(text, style: context.style.text.consoleSectionLabel);
  }
}

/// Subtle pill or circular button glyph (`A`, `B`, `X`, `Y`, `L`, `R`).
class ConsoleGlyph extends StatelessWidget {
  const ConsoleGlyph({super.key, required this.label});

  final String label;

  static const _wideLabels = {'L', 'R', 'ZL', 'ZR', 'L/R'};
  static const _leftRightLabels = {'←→', '←/→', '‹/›', '↔', '<>'};
  static const _upDownLabels = {'↕'};
  static const _dpadLabel = '←↕→';

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final isDpad = label == _dpadLabel;
    final isLeftRight = isDpad || _leftRightLabels.contains(label);
    final isUpDown = _upDownLabels.contains(label);
    final isWide =
        isLeftRight ||
        isUpDown ||
        _wideLabels.contains(label) ||
        label.length > 1;
    final height = isWide
        ? surfaces.consoleGlyphWideHeight
        : surfaces.consoleGlyphSize;
    final Widget child;
    if (isLeftRight) {
      final iconSize = surfaces.consoleGlyphArrowSize(height);
      child = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            LucideIcons.chevronLeft,
            size: iconSize,
            color: style.colors.onSurface,
          ),
          if (isDpad)
            Icon(
              LucideIcons.chevronsUpDown,
              size: surfaces.consoleGlyphUpDownSize(height),
              color: style.colors.onSurface,
            ),
          Icon(
            LucideIcons.chevronRight,
            size: iconSize,
            color: style.colors.onSurface,
          ),
        ],
      );
    } else if (isUpDown) {
      child = Icon(
        LucideIcons.chevronsUpDown,
        size: surfaces.consoleGlyphUpDownSize(height),
        color: style.colors.onSurface,
      );
    } else {
      child = Text(
        label,
        textAlign: TextAlign.center,
        style: isWide
            ? style.text.consoleGlyphWideLabel
            : style.text.consoleGlyphLabel,
      );
    }
    return Container(
      constraints: BoxConstraints(
        minWidth: isWide
            ? surfaces.consoleGlyphWideMinWidth
            : surfaces.consoleGlyphSize,
      ),
      height: height,
      padding: isWide ? surfaces.consoleGlyphWidePadding : EdgeInsets.zero,
      alignment: Alignment.center,
      decoration: surfaces.consoleGlyph(height: height, wide: isWide),
      child: child,
    );
  }
}

/// Rounded console card container with pure white focus ring separation.
class ConsoleCard extends StatelessWidget {
  const ConsoleCard({
    super.key,
    required this.child,
    this.focused = false,
    this.active = false,
    this.danger = false,
    this.dimmed = false,
    this.padding,
    this.onTap,
  });

  final Widget child;
  final bool focused;
  final bool active;
  final bool danger;

  /// Fades the content (not the focus ring) of a control that does nothing.
  final bool dimmed;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final decoration = danger
        ? surfaces.consoleCardDanger(focused: focused)
        : active
        ? surfaces.consoleCardActive(focused: focused)
        : surfaces.consoleCard(focused: focused);

    final content = AnimatedContainer(
      duration: context.motion.fast,
      curve: context.motion.standard,
      // The border is drawn inside the card, as on the mock-ups: it takes no
      // room of its own.
      padding: (padding ?? surfaces.consoleCardPadding)
          .subtract(decoration.padding)
          .clamp(EdgeInsets.zero, EdgeInsetsGeometry.infinity),
      decoration: decoration,
      child: dimmed
          ? Opacity(opacity: surfaces.consoleDisabledOpacity, child: child)
          : child,
    );

    if (onTap == null) return content;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: content,
    );
  }
}

/// Two-line rounded slider card: icon + label and tabular accent value on
/// row 1; rounded `5 px` track + accent fill + white `14 px` thumb on row 2.
class ConsoleSliderCard extends StatelessWidget {
  const ConsoleSliderCard({
    super.key,
    required this.label,
    required this.value,
    required this.displayValue,
    this.icon,
    this.min = 0,
    this.max = 100,
    this.focused = false,
    this.disabledReason,
    this.onTap,
    this.onChanged,
  });

  final String label;
  final double value;
  final String displayValue;
  final IconData? icon;
  final double min;
  final double max;
  final bool focused;

  /// Why the system cannot drive this control: it is dimmed, ignores presses
  /// and shows the reason. Null: the control works.
  final String? disabledReason;
  final VoidCallback? onTap;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final enabled = disabledReason == null;
    final span = (max - min).abs();
    final fraction = span <= 0 ? 0.0 : ((value - min) / span).clamp(0.0, 1.0);
    final trackHeight = surfaces.consoleSliderTrackHeight;
    final thumbSize = surfaces.consoleSliderThumbSize;

    return ConsoleCard(
      focused: focused,
      dimmed: !enabled,
      onTap: enabled ? onTap : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: surfaces.consoleIconSize,
                  color: style.colors.rowIcon,
                ),
                SizedBox(width: surfaces.consoleInlineGap),
              ],
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowLabel,
                ),
              ),
              SizedBox(width: surfaces.consoleInlineGap),
              Text(displayValue, style: style.text.consoleValue),
            ],
          ),
          if (disabledReason case final reason?)
            Text(
              reason,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleRowDescription,
            ),
          SizedBox(height: surfaces.consoleRowGap),
          LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final usable = (width - thumbSize).clamp(0.0, double.infinity);
              final fillWidth = width * fraction;
              final thumbLeft = usable * fraction;

              final bar = SizedBox(
                height: surfaces.consoleSliderAreaHeight,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      height: trackHeight,
                      width: double.infinity,
                      decoration: surfaces.consoleSliderTrack,
                    ),
                    AnimatedContainer(
                      duration: context.motion.fast,
                      curve: context.motion.standard,
                      height: trackHeight,
                      width: fillWidth,
                      decoration: surfaces.consoleSliderFill,
                    ),
                    AnimatedPositioned(
                      duration: context.motion.fast,
                      curve: context.motion.standard,
                      left: thumbLeft,
                      child: Container(
                        width: thumbSize,
                        height: thumbSize,
                        decoration: surfaces.consoleSliderThumb,
                      ),
                    ),
                  ],
                ),
              );

              if (!enabled || onChanged == null || width <= 0) return bar;
              void handle(Offset local) {
                final nextFraction = (local.dx / width).clamp(0.0, 1.0);
                onChanged!(min + span * nextFraction);
              }

              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => handle(d.localPosition),
                onHorizontalDragUpdate: (d) => handle(d.localPosition),
                child: bar,
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Option entry for [ConsoleSegmentedControl].
@immutable
class ConsoleSegmentedOption<T> {
  const ConsoleSegmentedOption({required this.value, required this.label});

  final T value;
  final String label;
}

/// Rounded card with optional `label` + tabular accent value, recessed dark
/// `segmentedTrack` trough, equal segments, solid `accent` active pill.
class ConsoleSegmentedControl<T> extends StatelessWidget {
  const ConsoleSegmentedControl({
    super.key,
    required this.options,
    required this.value,
    this.label,
    this.valueLabel,
    this.focused = false,
    this.disabledReason,
    this.onTap,
    this.onChanged,
  });

  final List<ConsoleSegmentedOption<T>> options;
  final T value;
  final String? label;
  final String? valueLabel;
  final bool focused;

  /// Why the system cannot drive this control: it is dimmed, ignores presses
  /// and shows the reason. Null: the control works.
  final String? disabledReason;
  final VoidCallback? onTap;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final enabled = disabledReason == null;
    String? resolvedValueLabel = valueLabel;
    if (resolvedValueLabel == null && label != null) {
      for (final opt in options) {
        if (opt.value == value) {
          resolvedValueLabel = opt.label;
          break;
        }
      }
    }

    return ConsoleCard(
      focused: focused,
      dimmed: !enabled,
      onTap: enabled ? onTap : null,
      padding: label != null
          ? surfaces.consoleCardPadding
          : surfaces.consoleTrackPadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    label!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowLabel,
                  ),
                ),
                if (resolvedValueLabel != null) ...[
                  SizedBox(width: surfaces.consoleInlineGap),
                  Text(
                    resolvedValueLabel,
                    style: style.text.consoleSegmentValue,
                  ),
                ],
              ],
            ),
            if (disabledReason case final reason?)
              Text(
                reason,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleRowDescription,
              ),
            SizedBox(height: surfaces.consoleRowGap),
          ],
          Container(
            padding: label != null
                ? surfaces.consoleTrackPadding
                : EdgeInsets.zero,
            decoration: label != null ? surfaces.consoleSegmentedTrack : null,
            child: Row(
              children: [
                for (final (index, opt) in options.indexed) ...[
                  if (index > 0) SizedBox(width: surfaces.consoleSmallGap),
                  Expanded(
                    child: _ConsoleSegmentPill(
                      label: opt.label,
                      selected: opt.value == value,
                      onTap: !enabled || onChanged == null
                          ? null
                          : () => onChanged!(opt.value),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ConsoleSegmentPill extends StatelessWidget {
  const _ConsoleSegmentPill({
    required this.label,
    required this.selected,
    this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final pill = AnimatedContainer(
      duration: context.motion.fast,
      curve: context.motion.standard,
      height: surfaces.consoleSegmentHeight,
      alignment: Alignment.center,
      decoration: surfaces.consoleSegment(selected: selected),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          label,
          maxLines: 1,
          style: style.text.consoleSegmentLabel.copyWith(
            color: selected
                ? style.colors.accentOn
                : style.colors.segmentInactiveText,
          ),
        ),
      ),
    );

    if (onTap == null) return pill;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: pill,
    );
  }
}

/// `68 px` quick-toggle tile: icon + status on top row, label on bottom row.
/// Uses `accentSoft` + `accentBorder` when active, `cardIdle` when inactive.
class ConsoleQuickTile extends StatelessWidget {
  const ConsoleQuickTile({
    super.key,
    required this.icon,
    required this.label,
    required this.statusLabel,
    this.active = false,
    this.focused = false,
    this.disabledReason,
  });

  final IconData icon;
  final String label;
  final String statusLabel;
  final bool active;
  final bool focused;

  /// Why the system cannot drive this control: it is dimmed, ignores presses
  /// and shows the reason. Null: the control works.
  final String? disabledReason;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final enabled = disabledReason == null;
    final tint = active ? colors.accent : colors.tileStatus;
    final iconColor = active ? colors.accent : colors.rowIcon;

    return ConsoleCard(
      padding: surfaces.consoleTilePadding,
      active: active && enabled,
      focused: focused,
      dimmed: !enabled,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, size: surfaces.consoleIconSize, color: iconColor),
              Flexible(
                child: Text(
                  disabledReason ?? statusLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleTileStatus.copyWith(color: tint),
                ),
              ),
            ],
          ),
          SizedBox(height: surfaces.consoleTileLabelGap),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.text.consoleTileLabel,
          ),
        ],
      ),
    );
  }
}

/// `56 px` WireGuard row: shield icon, title, status, monospace subtitle
/// (`tunnel · ip`) on the left; `< tunnel >` stepper on the right. Uses
/// `accentSoft` + `accentBorder` when active (never hardcoded green).
class ConsoleWireGuardRow extends StatelessWidget {
  const ConsoleWireGuardRow({
    super.key,
    required this.icon,
    required this.title,
    required this.statusLabel,
    required this.subtitle,
    required this.tunnelLabel,
    this.active = false,
    this.disabled = false,
    this.focused = false,
    this.onPrev,
    this.onNext,
  });

  final IconData icon;
  final String title;
  final String statusLabel;
  final String subtitle;
  final String tunnelLabel;
  final bool active;
  final bool disabled;
  final bool focused;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final statusColor = active && !disabled ? colors.accent : colors.tileStatus;

    return ConsoleCard(
      active: active && !disabled,
      focused: focused,
      child: Row(
        children: [
          Icon(
            icon,
            size: surfaces.consoleIconSize,
            color: active && !disabled ? colors.accent : colors.rowIcon,
          ),
          SizedBox(width: surfaces.consoleIconGap),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Shrinks together in a narrow drawer (large interface).
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(title, style: style.text.consoleRowLabelStrong),
                      SizedBox(width: surfaces.consoleInlineGap),
                      Text(
                        statusLabel,
                        maxLines: 1,
                        style: style.text.consoleTileStatus.copyWith(
                          color: statusColor,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleSubtitleMono,
                ),
              ],
            ),
          ),
          SizedBox(width: surfaces.consoleInlineGap),
          Opacity(
            opacity: disabled ? surfaces.consoleDisabledOpacity : 1.0,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _ConsoleChevron(
                  icon: LucideIcons.chevronLeft,
                  small: true,
                  onTap: disabled ? null : onPrev,
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: surfaces.consoleTunnelMinWidth,
                  ),
                  child: Text(
                    tunnelLabel,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleValueSmall.copyWith(
                      color: active && !disabled
                          ? colors.accent
                          : colors.textSecondary,
                    ),
                  ),
                ),
                _ConsoleChevron(
                  icon: LucideIcons.chevronRight,
                  small: true,
                  onTap: disabled ? null : onNext,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Rounded stepper row: label + optional description left; `< value >` right.
class ConsoleStepperRow extends StatelessWidget {
  const ConsoleStepperRow({
    super.key,
    required this.label,
    required this.valueText,
    this.icon,
    this.description,
    this.focused = false,
    this.disabledReason,
    this.onTap,
    this.onPrev,
    this.onNext,
  });

  final String label;
  final String valueText;
  final IconData? icon;
  final String? description;
  final bool focused;

  /// Why the system cannot drive this control: it is dimmed, ignores presses
  /// and shows the reason. Null: the control works.
  final String? disabledReason;
  final VoidCallback? onTap;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final enabled = disabledReason == null;

    return ConsoleCard(
      focused: focused,
      dimmed: !enabled,
      onTap: enabled ? onTap : null,
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          children: [
            if (icon case final icon?) ...[
              Icon(
                icon,
                size: surfaces.consoleIconSize,
                color: style.colors.rowIcon,
              ),
              SizedBox(width: surfaces.consoleIconGap),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowLabel,
                  ),
                  if (disabledReason ?? description case final description?)
                    Text(
                      description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleRowDescription,
                    ),
                ],
              ),
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            _ConsoleChevron(
              icon: LucideIcons.chevronLeft,
              onTap: enabled ? onPrev : null,
            ),
            SizedBox(width: surfaces.consoleStepperGap),
            ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: surfaces.consoleStepperValueMinWidth,
                // A long value is cut short: the label keeps its place.
                maxWidth: math.max(
                  surfaces.consoleStepperValueMinWidth,
                  constraints.maxWidth * surfaces.consoleStepperValueShare,
                ),
              ),
              child: Text(
                valueText,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleValue,
              ),
            ),
            SizedBox(width: surfaces.consoleStepperGap),
            _ConsoleChevron(
              icon: LucideIcons.chevronRight,
              onTap: enabled ? onNext : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Rounded toggle row: label + optional description left; `40×22 px` capsule
/// switch right (`accent` track when ON, white knob).
class ConsoleToggleRow extends StatelessWidget {
  const ConsoleToggleRow({
    super.key,
    required this.label,
    required this.checked,
    this.description,
    this.focused = false,
    this.disabledReason,
    this.onTap,
  });

  final String label;
  final bool checked;
  final String? description;
  final bool focused;

  /// Why the system cannot drive this control: it is dimmed, ignores presses
  /// and shows the reason. Null: the control works.
  final String? disabledReason;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final enabled = disabledReason == null;

    return ConsoleCard(
      focused: focused,
      dimmed: !enabled,
      onTap: enabled ? onTap : null,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowLabel,
                ),
                if (disabledReason ?? description case final description?)
                  Text(
                    description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowDescription,
                  ),
              ],
            ),
          ),
          SizedBox(width: surfaces.consoleInlineGap),
          AnimatedContainer(
            duration: context.motion.medium,
            curve: context.motion.standard,
            width: surfaces.consoleToggleWidth,
            height: surfaces.consoleToggleHeight,
            padding: EdgeInsets.all(surfaces.consoleToggleInset),
            alignment: checked ? Alignment.centerRight : Alignment.centerLeft,
            decoration: surfaces.consoleToggleTrack(
              on: checked,
              height: surfaces.consoleToggleHeight,
            ),
            child: Container(
              width: surfaces.consoleToggleKnobSize,
              height: surfaces.consoleToggleKnobSize,
              decoration: surfaces.consoleToggleKnob(on: checked),
            ),
          ),
        ],
      ),
    );
  }
}

/// Rounded action row: icon + label + optional description left; optional
/// trailing text + chevron right. Icon and label are red when [destructive] is
/// true.
class ConsoleActionRow extends StatelessWidget {
  const ConsoleActionRow({
    super.key,
    required this.label,
    this.icon,
    this.description,
    this.trailingText,
    this.destructive = false,
    this.focused = false,
    this.disabledReason,
    this.onTap,
  });

  final String label;
  final IconData? icon;
  final String? description;
  final String? trailingText;
  final bool destructive;
  final bool focused;

  /// Why the system cannot drive this control: it is dimmed, ignores presses
  /// and shows the reason. Null: the control works.
  final String? disabledReason;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final enabled = disabledReason == null;

    return ConsoleCard(
      focused: focused,
      dimmed: !enabled,
      onTap: enabled ? onTap : null,
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: surfaces.consoleIconSize,
              color: destructive ? colors.danger : colors.rowIcon,
            ),
            SizedBox(width: surfaces.consoleIconGap),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowLabel.copyWith(
                    color: destructive ? colors.dangerText : colors.rowLabel,
                  ),
                ),
                if (disabledReason ?? description case final description?)
                  Text(
                    description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowDescription,
                  ),
              ],
            ),
          ),
          if (trailingText != null) ...[
            SizedBox(width: surfaces.consoleInlineGap),
            // The label keeps most of the row beside a long path or command.
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: surfaces.consoleTrailingMaxWidth,
              ),
              child: Text(
                trailingText!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleRowDescription,
              ),
            ),
          ],
          SizedBox(width: surfaces.consoleSmallGap),
          Icon(
            LucideIcons.chevronRight,
            size: surfaces.consoleChevronSmallSize,
            color: colors.rowChevron,
          ),
        ],
      ),
    );
  }
}

/// Chevron pressed to step a value, in a square large enough for a finger.
class _ConsoleChevron extends StatelessWidget {
  const _ConsoleChevron({required this.icon, this.small = false, this.onTap});

  final IconData icon;
  final bool small;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox.square(
        dimension: small
            ? surfaces.consoleChevronSmallBox
            : surfaces.consoleChevronBox,
        child: Icon(
          icon,
          size: small
              ? surfaces.consoleChevronSmallSize
              : surfaces.consoleChevronSize,
          color: style.colors.rowIcon,
        ),
      ),
    );
  }
}
