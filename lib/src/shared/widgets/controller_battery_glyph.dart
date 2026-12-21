// Battery glyph of a wireless controller, shared by the status bar, the home
// footer and the Controllers page: a horizontal battery, red when low, with a
// bolt while charging.

import 'package:material_ui/material_ui.dart';

import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';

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
    final colors = context.launcher.theme.colors;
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
            outline: low ? colors.danger : colors.muted,
            color: low ? colors.danger : colors.onSurface,
          ),
        ),
        if (battery.charging)
          Icon(Icons.bolt_rounded, size: size * .7, color: colors.accent),
      ],
    );
  }
}

/// A controller's charge as a pill: gamepad glyph, battery, percentage. Meant
/// for a row list where the controllers themselves are listed.
class ControllerBatteryBadge extends StatelessWidget {
  const ControllerBatteryBadge({super.key, required this.battery});

  final ControllerBattery? battery;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    final reading = battery;
    if (reading == null) return const SizedBox.shrink();
    final percent = reading.percent;
    final low = reading.isLow && !reading.charging;
    final tone = low ? style.colors.danger : style.colors.muted;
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
      decoration: controllers.batteryBadge(tone),
      child: Padding(
        padding: controllers.batteryPadding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ControllerBatteryGlyph(
              battery: reading,
              size: controllers.batteryGlyphSize,
            ),
            SizedBox(width: controllers.batteryGap),
            Text(
              label,
              style: style.text.badge.copyWith(
                color: low ? style.colors.dangerSoft : style.colors.onSurface,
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
