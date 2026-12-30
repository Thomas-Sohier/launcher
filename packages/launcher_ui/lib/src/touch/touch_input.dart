// Touch screen and pointer input (Legion Go).
//
// Every surface is driven by the controller through the shell: a touch must
// reach the same intentions instead of growing its own. A widget wraps what a
// finger can hit in [Touchable], which reports a [TouchTarget] to the nearest
// [TouchInput]; the app mounts that next to its keyboard adapter and hands the
// target to `ShellController.touch`. The model is the console one: a first
// tap selects, a tap on the selection activates it (A).
//
// Without a [TouchInput] above it, [Touchable] is its child as is: widget
// tests and goldens stay untouched.

import 'package:flutter/widgets.dart';
import 'package:launcher_input/launcher_input.dart';

/// Where an indexed item lives; a modal's rows carry their own value instead.
enum TouchArea {
  tile,
  dock,

  /// A section of the home, in the filter bar.
  section,
  settingsCategory,
  settingsRow,

  /// An entry of the Controllers page.
  controllers,

  /// A row of the file browser panel in Settings.
  filePanel,
  choice,

  /// A key of the virtual keyboard; the value is its `(row, column)`.
  keyboard,
}

/// What a finger hit.
@immutable
sealed class TouchTarget {
  const TouchTarget();
}

/// A drawn controller button (footer hints), or a gesture standing for one:
/// the same as pressing [key].
final class TouchKey extends TouchTarget {
  const TouchKey(this.key);
  final NavKey key;

  @override
  bool operator ==(Object other) => other is TouchKey && other.key == key;

  @override
  int get hashCode => key.hashCode;
}

/// An item of an area: its index for tiles, dock and settings, its model
/// value (a `PowerAction`, an `OverlayChoice`…) for [TouchArea.choice].
final class TouchItem extends TouchTarget {
  const TouchItem(this.area, this.value);
  final TouchArea area;
  final Object value;

  @override
  bool operator ==(Object other) =>
      other is TouchItem && other.area == area && other.value == value;

  @override
  int get hashCode => Object.hash(area, value);
}

/// Receives the targets of the subtree.
class TouchInput extends InheritedWidget {
  const TouchInput({super.key, required this.onTouch, required super.child});

  final ValueChanged<TouchTarget> onTouch;

  static ValueChanged<TouchTarget>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<TouchInput>()?.onTouch;

  @override
  bool updateShouldNotify(TouchInput oldWidget) => oldWidget.onTouch != onTouch;
}

/// Reports [target] when tapped.
class Touchable extends StatelessWidget {
  const Touchable({super.key, required this.target, required this.child});

  final TouchTarget target;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final onTouch = TouchInput.maybeOf(context);
    if (onTouch == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onTouch(target),
      child: child,
    );
  }
}

/// Turns a swipe into steps of the D-pad, one every [step] logical pixels:
/// a finger moving left brings the next item, like scrolling a list.
class SwipeToNavigate extends StatefulWidget {
  const SwipeToNavigate({
    super.key,
    required this.axis,
    required this.step,
    required this.child,
  });

  final Axis axis;
  final double step;
  final Widget child;

  @override
  State<SwipeToNavigate> createState() => _SwipeToNavigateState();
}

class _SwipeToNavigateState extends State<SwipeToNavigate> {
  double _travel = 0;

  void _update(double delta, ValueChanged<TouchTarget> onTouch) {
    _travel += delta;
    final step = widget.step <= 0 ? 1.0 : widget.step;
    final horizontal = widget.axis == Axis.horizontal;
    while (_travel.abs() >= step) {
      final forward = _travel < 0;
      _travel += forward ? step : -step;
      onTouch(
        TouchKey(
          horizontal
              ? (forward ? NavKey.right : NavKey.left)
              : (forward ? NavKey.down : NavKey.up),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final onTouch = TouchInput.maybeOf(context);
    if (onTouch == null) return widget.child;
    void start(DragStartDetails _) => _travel = 0;
    return widget.axis == Axis.horizontal
        ? GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: start,
            onHorizontalDragUpdate: (d) => _update(d.delta.dx, onTouch),
            child: widget.child,
          )
        : GestureDetector(
            behavior: HitTestBehavior.translucent,
            onVerticalDragStart: start,
            onVerticalDragUpdate: (d) => _update(d.delta.dy, onTouch),
            child: widget.child,
          );
  }
}

/// The NavKey a drawn hint glyph stands for ('A', 'B', 'L', '+'…), if any.
NavKey? navKeyForHint(String button) => switch (button) {
  'A' => NavKey.a,
  'B' => NavKey.b,
  'X' => NavKey.x,
  'Y' => NavKey.y,
  'L' => NavKey.l,
  'R' => NavKey.r,
  '+' => NavKey.plus,
  '-' || '−' => NavKey.minus,
  _ => null,
};
