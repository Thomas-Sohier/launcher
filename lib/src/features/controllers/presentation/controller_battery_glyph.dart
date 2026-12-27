// Battery glyph of a wireless controller, shared by the status bar, the home
// footer and the Controllers page: a horizontal battery, red when low, with a
// bolt while charging.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';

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
    final colors = context.style.colors;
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
          Icon(LucideIcons.zap, size: size * .7, color: colors.accent),
      ],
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
