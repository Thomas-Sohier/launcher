// The console selection frame: a cyan outline drawn just outside the focused
// element, with a slow colour pulse and a short "pop" when focus arrives.
// The pulse breathes a few times then rests, so an idle screen draws nothing.
// Shared by the home tiles, the dock, the Guide menu and the settings lists so
// every screen speaks the same focus language.

import 'package:flutter/material.dart';

import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

class FocusFrame extends StatefulWidget {
  const FocusFrame({
    super.key,
    required this.active,
    required this.unit,
    required this.child,
    this.radius = 0,
    this.circle = false,
  });

  final bool active;

  /// Responsive multiplier applied to the 1080p frame tokens.
  final double unit;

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
    final tokens = context.launcher.theme.focus;
    _pulse.duration = tokens.pulse;
    _pulsePasses = tokens.pulsePasses;
    _pop.duration = tokens.pop;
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
          theme: context.launcher.theme,
          unit: widget.unit,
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
    required this.theme,
    required this.unit,
    required this.radius,
    required this.circle,
    required this.pulse,
    required this.pop,
  }) : super(repaint: Listenable.merge([pulse, pop]));

  final bool active;
  final LauncherTheme theme;
  final double unit;
  final double radius;
  final bool circle;
  final Animation<double> pulse;
  final Animation<double> pop;

  @override
  void paint(Canvas canvas, Size size) {
    if (!active) return;
    final tokens = theme.focus;
    final t = Curves.easeInOut.transform(pulse.value);
    final popped = Curves.easeOutBack.transform(pop.value);
    final thickness = tokens.thickness * unit;
    final outset =
        tokens.gap * unit +
        thickness / 2 +
        tokens.popOutset * unit * (1 - popped);
    final rect = (Offset.zero & size).inflate(outset);
    final rrect = circle
        ? RRect.fromRectAndRadius(rect, Radius.circular(rect.shortestSide / 2))
        : RRect.fromRectAndRadius(rect, Radius.circular(radius + outset));
    final color = Color.lerp(theme.accent, theme.accentGlow, t)!;
    final opacity = pop.value.clamp(0.0, 1.0);

    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness * 1.6
        ..color = color.withValues(
          alpha: tokens.glowOpacity * (.55 + .45 * t) * opacity,
        )
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          tokens.glowRadius * unit * .5,
        ),
    );
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = thickness
        ..color = color.withValues(alpha: opacity),
    );
    // A thin bright core gives the frame its lit, two-tone look.
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = (thickness * .28).clamp(1.0, 3.0)
        ..color = Colors.white.withValues(
          alpha: tokens.innerLineOpacity * (.4 + .6 * t) * opacity,
        ),
    );
  }

  @override
  bool shouldRepaint(_FramePainter old) =>
      old.active != active ||
      old.theme != theme ||
      old.unit != unit ||
      old.radius != radius ||
      old.circle != circle;
}
