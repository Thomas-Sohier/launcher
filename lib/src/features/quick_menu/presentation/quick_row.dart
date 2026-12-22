// One line of the quick menu: label, value or slider, and the mode segments.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_menu_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/models/quick_menu_state.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_labels.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_reveal.dart';
import 'package:switch_launcher/src/features/quick_menu/presentation/quick_values.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class QuickRowItem extends ConsumerWidget {
  const QuickRowItem({
    super.key,
    required this.row,
    required this.open,
    required this.layout,
  });

  final QuickItem row;

  /// Advanced settings expanded.
  final bool open;

  /// What decides where the row sits, for [QuickReveal].
  final Object layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      quickMenuProvider.select((current) => current == row),
    );
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    final view = ref.watch(quickRowViewProvider((row, strings)));
    final blocked = view.blocked;
    final color = blocked
        ? style.colors.onSurfaceDisabled
        : style.colors.onSurface;
    final label = Text(
      strings.text(quickLabel(row)),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style.text.menuItem.copyWith(color: color),
    );
    final icon = Icon(quickIcon(row), color: color, size: modal.itemIconSize);
    final fraction = view.fraction;
    final detail = view.detail;

    final trailing = switch (row) {
      QuickRow.performance => const SizedBox.shrink(),
      QuickRow.advanced => Icon(
        open ? Icons.expand_more_rounded : Icons.chevron_right_rounded,
        color: highlighted ? style.colors.accent : style.colors.muted,
        size: modal.itemIconSize,
      ),
      QuickPin() ||
      QuickRow.fpsLimit ||
      QuickRow.scalingFilter ||
      QuickRow.overlay => _Picker(
        value: view.text,
        color: color,
        highlighted: highlighted && !blocked,
      ),
      _ => Text(view.text, style: style.text.quickValue.copyWith(color: color)),
    };

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: row == QuickRow.performance
              ? modal.segmentHeight + modal.segmentTrackPadding.vertical
              : modal.quickLineHeight,
          child: Row(
            children: [
              icon,
              SizedBox(width: modal.itemIconGap),
              if (row == QuickRow.performance) ...[
                SizedBox(width: modal.modeLabelWidth, child: label),
                const Expanded(child: _Segments()),
              ] else ...[
                Expanded(child: label),
                trailing,
              ],
            ],
          ),
        ),
        if (fraction != null) ...[
          SizedBox(height: modal.sliderGap),
          ClipRRect(
            borderRadius: style.radii.borderSmall,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: fraction.clamp(0.0, 1.0)),
              duration: context.motion.medium,
              curve: context.motion.standard,
              builder: (context, level, _) => LinearProgressIndicator(
                value: level,
                minHeight: modal.sliderHeight,
                color: style.colors.accent,
                backgroundColor: style.colors.divider,
              ),
            ),
          ),
        ],
        if (detail != null) Text(detail, style: style.text.itemDetail),
      ],
    );

    final item = Padding(
      padding: modal.quickRowMargin,
      child: FocusFrame(
        active: highlighted,
        radius: style.radii.small,
        child: AnimatedContainer(
          duration: context.motion.fast,
          curve: context.motion.standard,
          padding: modal.quickRowPadding,
          decoration: style.surfaces.menuRow(focused: highlighted),
          child: content,
        ),
      ),
    );
    // Touch: a first tap selects the row; on the selected row the left half
    // is ← and the right half →, like the D-pad on the value.
    final onTouch = TouchInput.maybeOf(context);
    if (onTouch == null) return _revealed(highlighted, item);
    final tappable = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapUp: (details) {
        if (!highlighted) {
          onTouch(TouchItem(TouchArea.choice, row));
          if (row == QuickRow.advanced) onTouch(const TouchKey(NavKey.a));
          return;
        }
        if (row == QuickRow.advanced) {
          onTouch(const TouchKey(NavKey.a));
          return;
        }
        final width = context.size?.width ?? 0;
        onTouch(
          TouchKey(
            details.localPosition.dx < width / 2 ? NavKey.left : NavKey.right,
          ),
        );
      },
      child: item,
    );
    return _revealed(highlighted, tappable);
  }

  Widget _revealed(bool highlighted, Widget child) =>
      QuickReveal(active: highlighted, layout: (row, layout), child: child);
}

/// `‹ value ›`, the chevrons in the accent while focused.
class _Picker extends StatelessWidget {
  const _Picker({
    required this.value,
    required this.color,
    required this.highlighted,
  });

  final String value;
  final Color color;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    Widget chevron(IconData icon) => Icon(
      icon,
      color: highlighted ? style.colors.accent : style.colors.muted,
      size: modal.itemIconSize,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        chevron(Icons.chevron_left_rounded),
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: modal.pickerValueWidth),
          child: Text(
            value,
            textAlign: TextAlign.center,
            style: style.text.quickValue.copyWith(color: color),
          ),
        ),
        chevron(Icons.chevron_right_rounded),
      ],
    );
  }
}

/// The modes the machine reports, the current one filled.
class _Segments extends ConsumerWidget {
  const _Segments();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:profiles, :current) = ref.watch(
      quickSettingsProvider.select(
        (s) => (profiles: ValueList(s.profiles), current: s.profile),
      ),
    );
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    return Container(
      padding: modal.segmentTrackPadding,
      decoration: style.surfaces.segmentTrack,
      child: Row(
        children: [
          for (final id in profiles)
            Expanded(
              child: Touchable(
                target: TouchItem(TouchArea.choice, QuickSegment(id)),
                child: AnimatedContainer(
                  duration: context.motion.fast,
                  height: modal.segmentHeight,
                  alignment: Alignment.center,
                  decoration: style.surfaces.segment(selected: id == current),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      quickModeLabel(strings, id),
                      style: style.text.chipLabel.copyWith(
                        color: id == current
                            ? style.colors.onAccent
                            : style.colors.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
