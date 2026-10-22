// Battery glyph of a wireless controller, shared by the status bar, the home
// footer and the Controllers page: a horizontal battery, red when low, with a
// bolt while charging.

import 'package:flutter/material.dart';

import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Just the battery: outline, charge, bolt. The caller adds its own gamepad
/// glyph, so the status bar and the footer stay free to draw theirs.
class ControllerBatteryGlyph extends StatelessWidget {
  const ControllerBatteryGlyph({
    super.key,
    required this.battery,
    required this.size,
  });

  final ControllerBattery battery;

  /// Height of the battery outline; the rest scales from it.
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final low = battery.isLow && !battery.charging;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(
          size: Size(size * 1.05, size * .55),
          painter: _BatteryPainter(
            fill: battery.fill,
            // An almost empty battery still reads as "low" through its
            // outline, not only through the two-pixel charge left in it.
            outline: low ? theme.danger : theme.muted,
            color: low ? theme.danger : theme.onSurface,
          ),
        ),
        if (battery.charging)
          Icon(Icons.bolt_rounded, size: size * .7, color: theme.accent),
      ],
    );
  }
}

/// A controller's charge as a pill: gamepad glyph, battery, percentage. Meant
/// for a row list where the controllers themselves are listed.
class ControllerBatteryBadge extends StatelessWidget {
  const ControllerBatteryBadge({
    super.key,
    required this.battery,
    required this.unit,
  });

  final ControllerBattery? battery;

  /// Scale of the surrounding page.
  final double unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final strings = context.launcher.strings;
    final reading = battery;
    if (reading == null) return const SizedBox.shrink();
    final percent = reading.percent;
    final low = reading.isLow && !reading.charging;
    final color = low ? theme.danger : theme.muted;
    final label = percent == null
        ? strings.text(switch (reading.level) {
            BatteryLevel.critical => 'Critical',
            BatteryLevel.low => 'Low',
            BatteryLevel.normal => 'Normal',
            BatteryLevel.high => 'High',
            BatteryLevel.full => 'Full',
            BatteryLevel.unknown => 'Battery',
          })
        : '$percent %';
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: color.withValues(alpha: .45)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 12 * unit,
          vertical: 8 * unit,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ControllerBatteryGlyph(battery: reading, size: 18 * unit),
            SizedBox(width: 10 * unit),
            Text(
              label,
              style: TextStyle(
                color: low ? const Color(0xFFFF8A96) : theme.onSurface,
                fontSize: 17 * unit,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BatteryPainter extends CustomPainter {
  const _BatteryPainter({
    required this.fill,
    required this.outline,
    required this.color,
  });

  final double fill;
  final Color outline;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.height * .12;
    final capWidth = size.width * .08;
    final body = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - capWidth - stroke,
      size.height - stroke,
    );
    final radius = Radius.circular(size.height * .22);
    canvas.drawRRect(
      RRect.fromRectAndRadius(body, radius),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = outline,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(
          body.right + stroke / 2,
          size.height * .3,
          capWidth,
          size.height * .4,
        ),
        Radius.circular(capWidth / 2),
      ),
      Paint()..color = outline,
    );
    final inner = body.deflate(stroke * 1.2);
    // A sliver stays visible on an empty battery.
    final level = fill.clamp(.06, 1.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(inner.left, inner.top, inner.width * level, inner.height),
        Radius.circular(size.height * .1),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_BatteryPainter old) =>
      old.fill != fill || old.outline != outline || old.color != color;
}
