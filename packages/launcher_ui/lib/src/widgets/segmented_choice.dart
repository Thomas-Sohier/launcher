// Segmented pill selector shared by the quick menu and game configuration page.

import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/touch/touch_input.dart';
import 'package:material_ui/material_ui.dart';

class SegmentedChoice<T> extends StatelessWidget {
  const SegmentedChoice({
    super.key,
    required this.items,
    required this.selected,
    required this.labelBuilder,
    this.targetBuilder,
    this.height,
    this.trackPadding,
  });

  final List<T> items;
  final T? selected;
  final String Function(T item) labelBuilder;
  final TouchTarget Function(T item)? targetBuilder;
  final double? height;
  final EdgeInsets? trackPadding;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final segmentHeight = height ?? modal.segmentHeight;
    final padding = trackPadding ?? modal.segmentTrackPadding;
    return Container(
      padding: padding,
      decoration: style.surfaces.segmentTrack,
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: _wrapTouch(
                targetBuilder?.call(item),
                AnimatedContainer(
                  duration: context.motion.fast,
                  height: segmentHeight,
                  alignment: Alignment.center,
                  decoration: style.surfaces.segment(
                    selected: item == selected,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      labelBuilder(item),
                      style: style.text.chipLabel.copyWith(
                        color: item == selected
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

  Widget _wrapTouch(TouchTarget? target, Widget child) =>
      target == null ? child : Touchable(target: target, child: child);
}
