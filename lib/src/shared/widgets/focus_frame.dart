// The console selection frame: a cyan outline drawn just outside the focused
// element, with a slow colour pulse and a short "pop" when focus arrives.
// The pulse breathes a few times then rests, so an idle screen draws nothing.
// Shared by the home tiles, the dock, the Guide menu and the settings lists so
// every screen speaks the same focus language.

import 'package:material_ui/material_ui.dart';

import 'package:switch_launcher/src/shared/theme/launcher_focus.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';

class FocusFrame extends StatefulWidget {
  const FocusFrame({
    super.key,
    required this.active,
    required this.child,
    this.radius = 0,
    this.circle = false,
  });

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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final focus = context.style.focus;
    _pulse.duration = focus.pulse;
    _pulsePasses = focus.pulsePasses;
    _pop.duration = focus.pop;
    // Accessibility setting, also used by widget tests to settle frames.
    _animate = !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    _sync(popIn: false);
  }

  @override
  void didUpdateWidget(covariant FocusFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync(popIn: widget.active);
  }

  void _sync({required bool popIn}) {
    if (!widget.active || !_animate) {
      _pulse
        ..stop()
        ..value = .5;
      _pop.value = 1;
      return;
    }
    if (popIn || !_pulse.isAnimating) {
      _pulse
        ..value = 0
        ..repeat(reverse: true, count: _pulsePasses);
    }
    if (popIn) _pop.forward(from: 0);
  }

  @override
  void dispose() {
    _pulse.dispose();
    _pop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // The boundary keeps the frame's animation frames out of the parent's
    // layer: only the outline is re-recorded, never the screen around it.
    return RepaintBoundary(
      child: CustomPaint(
        foregroundPainter: _FramePainter(
          active: widget.active,
          focus: context.style.focus,
          radius: widget.radius,
          circle: widget.circle,
          pulse: _pulse,
          pop: _pop,
        ),
        child: RepaintBoundary(child: widget.child),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  _FramePainter({
    required this.active,
    required this.focus,
    required this.radius,
    required this.circle,
    required this.pulse,
    required this.pop,
  }) : super(repaint: Listenable.merge([pulse, pop]));

  final bool active;
  final LauncherFocusStyle focus;
  final double radius;
  final bool circle;
  final Animation<double> pulse;
  final Animation<double> pop;

  @override
  void paint(Canvas canvas, Size size) {
    if (!active) return;
    final t = Curves.easeInOut.transform(pulse.value);
    final popped = Curves.easeOutBack.transform(pop.value);
    final outset =
        focus.gap + focus.thickness / 2 + focus.popOutset * (1 - popped);
    final rect = (Offset.zero & size).inflate(outset);
    final rrect = circle
        ? RRect.fromRectAndRadius(rect, Radius.circular(rect.shortestSide / 2))
        : RRect.fromRectAndRadius(rect, Radius.circular(radius + outset));
    final opacity = pop.value.clamp(0.0, 1.0);

    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = focus.glowWidth
        ..color = focus.glow(t, opacity)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, focus.glowBlur),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = focus.thickness
        ..color = focus.line(t, opacity),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = focus.coreWidth
        ..color = focus.core(t, opacity),
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.active != active ||
      old.focus != focus ||
      old.radius != radius ||
      old.circle != circle;
}
