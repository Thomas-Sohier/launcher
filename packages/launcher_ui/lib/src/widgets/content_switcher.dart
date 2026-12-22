// New content coming in: a short fade with a small directional slide, when
// [value] changes. Only the incoming content moves — the previous one is gone
// at once, so nothing is built twice and the child keeps its state (a scroll
// controller, global keys). Paint only: no layout animation.

import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:material_ui/material_ui.dart';

class ContentSwitcher extends StatefulWidget {
  const ContentSwitcher({
    super.key,
    required this.value,
    this.axis = Axis.vertical,
    this.direction,
    this.from = 0,
    required this.child,
  });

  /// What [child] shows; a change (by `==`) replays the entrance.
  final Object? value;

  /// Axis of the slide.
  final Axis axis;

  /// Side the new content comes from: 1 below or right (moving forward), -1
  /// above or left, 0 fades without moving. Null: from the order of two
  /// numeric [value]s (a category index), else 0.
  final int? direction;

  /// Opacity the entrance starts at.
  final double from;

  final Widget child;

  @override
  State<ContentSwitcher> createState() => _ContentSwitcherState();
}

class _ContentSwitcherState extends State<ContentSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: 1,
  );
  var _direction = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!context.motion.enabled) _controller.value = 1;
  }

  @override
  void didUpdateWidget(ContentSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.value == widget.value) return;
    final (before, after) = (oldWidget.value, widget.value);
    _direction =
        widget.direction ??
        (before is num && after is num ? (after - before).sign.toInt() : 0);
    final motion = context.motion;
    if (!motion.enabled) return;
    _controller
      ..duration = motion.medium
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double get _progress => context.motion.standard.transform(_controller.value);

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: RepaintBoundary(child: widget.child),
    builder: (context, child) {
      final t = _progress;
      final travel = _controller.value == 1 || _direction == 0
          ? 0.0
          : context.style.contentShift * _direction * (1 - t);
      return Opacity(
        opacity: widget.from + (1 - widget.from) * t,
        child: Transform.translate(
          offset: widget.axis == Axis.vertical
              ? Offset(0, travel)
              : Offset(travel, 0),
          child: child,
        ),
      );
    },
  );
}
