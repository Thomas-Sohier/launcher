// The controller focus frame: a crisp white outline on the edge of the
// focused element with a soft accent ring and a short "pop" when focus
// arrives. Strictly distinct from active accent states.
// The frame and its child can also lift while focused, go down when
// activated and nudge against an edge ([FocusFeedback]); those are paint
// transforms: nothing is rebuilt or laid out again.
// Shared by the home tiles, the dock, the Guide menu and the settings lists so
// every screen speaks the same focus language.

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/src/theme/launcher_focus.dart';
import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/theme/launcher_ui_scope.dart';
import 'package:launcher_ui/src/widgets/focus_feedback.dart';
import 'package:material_ui/material_ui.dart';

class FocusFrame extends StatefulWidget {
  const FocusFrame({
    super.key,
    required this.active,
    required this.child,
    this.radius = 0,
    this.circle = false,
    this.raise = 0,
    this.outline = true,
  });

  /// False on a child that draws its own focus ring: only the motions stay.
  final bool outline;

  /// How far the frame and child move up while focused. Kept for elements with
  /// room around them (tiles): a list row stays where it is.
  final double raise;

  final bool active;

  /// Corner radius of [child]; the frame follows it at a constant distance.
  final double radius;
  final bool circle;
  final Widget child;

  @override
  State<FocusFrame> createState() => _FocusFrameState();
}

class _FocusFrameState extends State<FocusFrame> with TickerProviderStateMixin {
  // Durations come from the theme, which is only readable once the element
  // is mounted: they are set in didChangeDependencies.
  late final AnimationController _pulse = AnimationController(vsync: this);
  late int _pulsePasses;
  late final AnimationController _pop = AnimationController(
    vsync: this,
    value: 1,
  );
  var _animate = true;
  var _pulses = true;
  var _pulseDone = false;

  late final AnimationController _lift = AnimationController.unbounded(
    vsync: this,
    value: widget.active ? 1 : 0,
  );
  late final AnimationController _impulse = AnimationController(
    vsync: this,
    value: 1,
  );
  var _impulseKind = FocusImpulse.press;
  NavKey? _impulseKey;
  FocusFeedback? _feedback;
  FocusFeedback? _attached;
  var _muted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final focus = context.style.focus;
    _pulse.duration = focus.pulse;
    _pulsePasses = focus.pulsePasses;
    _pop.duration = focus.pop;
    // Accessibility setting, also used by widget tests to settle frames.
    _animate = context.motion.enabled;
    _pulses = !FocusPulseOff.of(context);
    _sync(popIn: false);
    if (!_animate) {
      _lift.value = widget.active ? 1 : 0;
      _impulse.value = 1;
    }
    _feedback = context
        .dependOnInheritedWidgetOfExactType<LauncherUiScope>()
        ?.feedback;
    _muted = FocusFeedbackMute.of(context);
    _syncFeedback();
  }

  /// Takes the signals while focused and on top. Only on a change: the order
  /// of attachment says which frame answers.
  void _syncFeedback() {
    final next = widget.active && !_muted ? _feedback : null;
    if (identical(next, _attached)) return;
    _attached?.detach(_onImpulse);
    _attached = next;
    next?.attach(_onImpulse);
  }

  void _onImpulse(FocusImpulse impulse, NavKey? key) {
    if (!mounted || !_animate) return;
    final motion = context.motion;
    _impulseKind = impulse;
    _impulseKey = key;
    _impulse.duration = impulse == FocusImpulse.press
        ? motion.press
        : motion.bump;
    _impulse.forward(from: 0);
  }

  void _moveLift() {
    final motion = context.motion;
    if (widget.active) {
      _lift.animateTo(1, duration: motion.fast, curve: motion.emphasised);
    } else {
      _impulse.value = 1;
      _lift.animateTo(0, duration: motion.fast, curve: motion.standard);
    }
  }

  /// The transform of frame and child at [size]; null at rest and flat.
  Matrix4? _transform(Size size) {
    var scale = 1.0;
    var offset = Offset(0, -widget.raise * _lift.value);
    if (_impulse.value < 1) {
      final focus = context.style.focus;
      final wave = math.sin(
        math.pi * context.motion.decelerate.transform(_impulse.value),
      );
      switch (_impulseKind) {
        case FocusImpulse.press:
          // The same few units on every element, whatever its size.
          final depth = math.min(
            .05,
            2 * focus.pressInset / math.max(1.0, size.longestSide),
          );
          scale *= 1 - depth * wave;
        case FocusImpulse.bump:
          final towards = switch (_impulseKey) {
            NavKey.left || NavKey.l || NavKey.minus => const Offset(-1, 0),
            NavKey.up => const Offset(0, -1),
            NavKey.down => const Offset(0, 1),
            _ => const Offset(1, 0),
          };
          offset += towards * (focus.nudge * wave);
      }
    }
    if (scale == 1 && offset == Offset.zero) return null;
    final center = size.center(Offset.zero);
    return Matrix4.identity()
      ..translateByDouble(center.dx + offset.dx, center.dy + offset.dy, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1)
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
  }

  @override
  void didUpdateWidget(covariant FocusFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      _sync(popIn: widget.active);
      _moveLift();
      _syncFeedback();
    }
  }

  void _sync({required bool popIn}) {
    if (!widget.active || !_animate) {
      _pulse
        ..stop()
        ..value = .5;
      _pop.value = 1;
      _pulseDone = false;
      return;
    }
    if (!_pulses || _pulsePasses <= 0) {
      _pulse
        ..stop()
        ..value = 0;
      _pulseDone = false;
    } else if (popIn || (!_pulse.isAnimating && !_pulseDone)) {
      _pulseDone = true;
      _pulse
        ..value = 0
        ..repeat(reverse: true, count: _pulsePasses);
    }
    if (popIn) _pop.forward(from: 0);
  }

  @override
  void dispose() {
    _attached?.detach(_onImpulse);
    _pulse.dispose();
    _pop.dispose();
    _lift.dispose();
    _impulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The boundary keeps the frame's animation frames out of the parent's
    // layer: only the outline is re-recorded, never the screen around it.
    return RepaintBoundary(
      child: _PaintMotion(
        repaint: Listenable.merge([_lift, _impulse]),
        transform: _transform,
        child: CustomPaint(
          foregroundPainter: _FramePainter(
            active: widget.active && widget.outline,
            focus: context.style.focus,
            motion: context.motion,
            radius: widget.radius,
            circle: widget.circle,
            pulse: _pulse,
            pop: _pop,
          ),
          child: RepaintBoundary(child: widget.child),
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter({
    required this.active,
    required this.focus,
    required this.motion,
    required this.radius,
    required this.circle,
    required this.pulse,
    required this.pop,
  }) : super(repaint: Listenable.merge([pulse, pop]));

  final bool active;
  final LauncherFocusStyle focus;
  final LauncherMotion motion;
  final double radius;
  final bool circle;
  final Animation<double> pulse;
  final Animation<double> pop;

  @override
  void paint(Canvas canvas, Size size) {
    if (!active) return;
    final t = motion.smooth.transform(pulse.value);
    final popped = motion.emphasised.transform(pop.value);
    // The outline sits astride the edge, the ring just outside it.
    final outset = focus.popOutset * (1 - popped);
    RRect at(double distance) {
      final rect = (Offset.zero & size).inflate(outset + distance);
      return RRect.fromRectAndRadius(
        rect,
        Radius.circular(
          circle ? rect.shortestSide / 2 : radius + outset + distance,
        ),
      );
    }

    final opacity = pop.value.clamp(0.0, 1.0);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = focus.ring
      ..color = focus.glow(t, opacity);
    canvas.drawRRect(at(focus.ring / 2), paint);
    final rrect = at(0);
    paint
      ..strokeWidth = focus.thickness
      ..color = focus.line(t, opacity);
    canvas.drawRRect(rrect, paint);
    if (focus.coreWidth > 0) {
      paint
        ..strokeWidth = focus.coreWidth
        ..color = focus.core(t, opacity);
      canvas.drawRRect(rrect, paint);
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.active != active ||
      old.focus != focus ||
      old.motion != motion ||
      old.radius != radius ||
      old.circle != circle;
}

/// Paints its child under a transform read at each paint: an animation only
/// recomposites, the child is neither rebuilt nor laid out.
class _PaintMotion extends SingleChildRenderObjectWidget {
  const _PaintMotion({
    required this.repaint,
    required this.transform,
    required super.child,
  });

  final Listenable repaint;
  final Matrix4? Function(Size size) transform;

  @override
  _RenderPaintMotion createRenderObject(BuildContext context) =>
      _RenderPaintMotion(repaint, transform);

  @override
  void updateRenderObject(BuildContext context, _RenderPaintMotion renderer) {
    renderer.update(repaint, transform);
  }
}

class _RenderPaintMotion extends RenderProxyBox {
  _RenderPaintMotion(this._repaint, this._transform);

  Listenable _repaint;
  Matrix4? Function(Size size) _transform;

  void update(Listenable repaint, Matrix4? Function(Size size) transform) {
    if (attached) {
      _repaint.removeListener(markNeedsPaint);
      repaint.addListener(markNeedsPaint);
    }
    _repaint = repaint;
    _transform = transform;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final matrix = _transform(size);
    if (matrix == null) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    layer = context.pushTransform(
      needsCompositing,
      offset,
      matrix,
      super.paint,
      oldLayer: layer as TransformLayer?,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    final matrix = _transform(size);
    if (matrix != null) transform.multiply(matrix);
  }
}
