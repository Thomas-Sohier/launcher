// Atomic console presentation widgets matching the Bazzite UI handoff.
//
// Pure presentation only: no Riverpod, no app imports. Every colour, radius,
// decoration, spacing and animation duration comes from `context.style` and
// `context.motion`.

import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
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
  const ConsoleGlyph({super.key, required this.label, this.wide = false});

  final String label;
  final bool wide;

  static const _wideLabels = {'L', 'R', 'ZL', 'ZR', 'L/R'};
  static const _leftRightLabels = {'←→', '←/→', '‹/›', '↔', '<>'};
  static const _upDownLabels = {'↕'};

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final isLeftRight = _leftRightLabels.contains(label);
    final isUpDown = _upDownLabels.contains(label);
    final isWide =
        wide ||
        isLeftRight ||
        isUpDown ||
        _wideLabels.contains(label) ||
        label.length > 1;
    final height = isWide
        ? surfaces.consoleGlyphWideHeight
        : surfaces.consoleGlyphSize;
    final Widget child;
    if (isLeftRight) {
      final iconSize = height * .62;
      child = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.chevron_left_rounded,
            size: iconSize,
            color: style.colors.onSurface,
          ),
          Icon(
            Icons.chevron_right_rounded,
            size: iconSize,
            color: style.colors.onSurface,
          ),
        ],
      );
    } else if (isUpDown) {
      child = Icon(
        Icons.unfold_more_rounded,
        size: height * .68,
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
    this.padding,
    this.borderRadius,
    this.height,
    this.onTap,
  });

  final Widget child;
  final bool focused;
  final bool active;
  final bool danger;
  final EdgeInsetsGeometry? padding;
  final BorderRadius? borderRadius;
  final double? height;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final decoration = danger
        ? surfaces.consoleCardDanger(
            focused: focused,
            borderRadius: borderRadius,
          )
        : active
        ? surfaces.consoleCardActive(
            focused: focused,
            borderRadius: borderRadius,
          )
        : surfaces.consoleCard(focused: focused, borderRadius: borderRadius);

    final content = AnimatedContainer(
      duration: context.motion.fast,
      curve: context.motion.standard,
      height: height,
      padding: padding ?? surfaces.consoleCardPadding,
      decoration: decoration,
      child: child,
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
  final VoidCallback? onTap;
  final ValueChanged<double>? onChanged;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final span = (max - min).abs();
    final fraction = span <= 0 ? 0.0 : ((value - min) / span).clamp(0.0, 1.0);
    final trackHeight = surfaces.consoleSliderTrackHeight;
    final thumbSize = surfaces.consoleSliderThumbSize;

    return ConsoleCard(
      focused: focused,
      onTap: onTap,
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
                  color: style.colors.muted,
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

              if (onChanged == null || width <= 0) return bar;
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
    this.onTap,
    this.onChanged,
  });

  final List<ConsoleSegmentedOption<T>> options;
  final T value;
  final String? label;
  final String? valueLabel;
  final bool focused;
  final VoidCallback? onTap;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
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
      onTap: onTap,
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
                  Text(resolvedValueLabel, style: style.text.consoleValue),
                ],
              ],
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
                      onTap: onChanged == null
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
/// Uses `accentSoft` + `accentBorder` when active, `dangerFillSoft` +
/// `dangerBorder` when [danger] is true, and `cardIdle` when inactive.
class ConsoleQuickTile extends StatelessWidget {
  const ConsoleQuickTile({
    super.key,
    required this.icon,
    required this.label,
    required this.statusLabel,
    this.active = false,
    this.danger = false,
    this.focused = false,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final String statusLabel;
  final bool active;
  final bool danger;
  final bool focused;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final tint = danger
        ? colors.danger
        : active
        ? colors.accent
        : colors.textSubtle;
    final iconColor = danger
        ? colors.danger
        : active
        ? colors.accent
        : colors.muted;
    final labelColor = active || danger
        ? colors.onSurface
        : colors.textSecondary;

    return ConsoleCard(
      height: surfaces.consoleTileHeight,
      padding: surfaces.consoleTilePadding,
      active: active && !danger,
      danger: danger,
      focused: focused,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, size: surfaces.consoleIconSize, color: iconColor),
              Flexible(
                child: Text(
                  statusLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleTileStatus.copyWith(color: tint),
                ),
              ),
            ],
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.text.consoleTileLabel.copyWith(color: labelColor),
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
    this.onTap,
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
  final VoidCallback? onTap;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final statusColor = active ? colors.accent : colors.textSubtle;

    return ConsoleCard(
      height: surfaces.consoleWireGuardHeight,
      active: active && !disabled,
      focused: focused,
      onTap: onTap,
      child: Row(
        children: [
          Icon(
            icon,
            size: surfaces.consoleIconSize,
            color: active && !disabled ? colors.accent : colors.muted,
          ),
          SizedBox(width: surfaces.consoleInlineGap),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(title, style: style.text.consoleRowLabel),
                    SizedBox(width: surfaces.consoleInlineGap),
                    Flexible(
                      child: Text(
                        statusLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleTileStatus.copyWith(
                          color: statusColor,
                        ),
                      ),
                    ),
                  ],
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
            opacity: disabled ? 0.35 : 1.0,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: disabled ? null : onPrev,
                  child: Icon(
                    Icons.chevron_left_rounded,
                    size: surfaces.consoleChevronSize,
                    color: colors.muted,
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: surfaces.consoleStepperValueMinWidth,
                  ),
                  child: Text(
                    tunnelLabel,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleValue.copyWith(
                      color: active && !disabled
                          ? colors.accent
                          : colors.textSecondary,
                    ),
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: disabled ? null : onNext,
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: surfaces.consoleChevronSize,
                    color: colors.muted,
                  ),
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
    this.description,
    this.leading,
    this.focused = false,
    this.onTap,
    this.onPrev,
    this.onNext,
  });

  final String label;
  final String valueText;
  final String? description;
  final Widget? leading;
  final bool focused;
  final VoidCallback? onTap;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;

    return ConsoleCard(
      focused: focused,
      onTap: onTap,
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
                if (description != null)
                  Text(
                    description!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowDescription,
                  ),
              ],
            ),
          ),
          SizedBox(width: surfaces.consoleInlineGap),
          if (leading != null) ...[
            leading!,
            SizedBox(width: surfaces.consoleInlineGap),
          ],
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onPrev,
            child: Icon(
              Icons.chevron_left_rounded,
              size: surfaces.consoleChevronSize,
              color: colors.muted,
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: surfaces.consoleStepperValueMinWidth,
            ),
            child: Text(
              valueText,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleValue,
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onNext,
            child: Icon(
              Icons.chevron_right_rounded,
              size: surfaces.consoleChevronSize,
              color: colors.muted,
            ),
          ),
        ],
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
    this.onTap,
  });

  final String label;
  final bool checked;
  final String? description;
  final bool focused;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;

    return ConsoleCard(
      focused: focused,
      onTap: onTap,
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
                if (description != null)
                  Text(
                    description!,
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
/// trailing text + chevron right. Uses `dangerFillSoft` + `dangerBorder` when
/// [destructive] is true.
class ConsoleActionRow extends StatelessWidget {
  const ConsoleActionRow({
    super.key,
    required this.label,
    this.icon,
    this.description,
    this.trailingText,
    this.destructive = false,
    this.focused = false,
    this.onTap,
  });

  final String label;
  final IconData? icon;
  final String? description;
  final String? trailingText;
  final bool destructive;
  final bool focused;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;

    return ConsoleCard(
      danger: destructive,
      focused: focused,
      onTap: onTap,
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(
              icon,
              size: surfaces.consoleIconSize,
              color: destructive ? colors.danger : colors.muted,
            ),
            SizedBox(width: surfaces.consoleInlineGap),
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
                if (description != null)
                  Text(
                    description!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowDescription,
                  ),
              ],
            ),
          ),
          if (trailingText != null) ...[
            SizedBox(width: surfaces.consoleInlineGap),
            Text(trailingText!, style: style.text.consoleRowDescription),
          ],
          SizedBox(width: surfaces.consoleSmallGap),
          Icon(
            Icons.chevron_right_rounded,
            size: surfaces.consoleChevronSize,
            color: colors.textSubtle,
          ),
        ],
      ),
    );
  }
}
