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
          size: Size(
            size * BatteryGlyphShape.width,
            size * BatteryGlyphShape.height,
          ),
          painter: _BatteryPainter(
            fill: battery.fill,
            // An almost empty battery still reads as "low" through its
            // outline, not only through the two-pixel charge left in it.
            outline: low ? colors.danger : colors.muted,
            color: low ? colors.danger : colors.onSurface,
          ),
        ),
        if (battery.charging)
          Icon(
            LucideIcons.zap,
            size: size * BatteryGlyphShape.bolt,
            color: colors.accent,
          ),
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
    final stroke = size.height * BatteryGlyphShape.stroke;
    final capWidth = size.width * BatteryGlyphShape.capWidth;
    final body = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - capWidth - stroke,
      size.height - stroke,
    );
    final radius = Radius.circular(size.height * BatteryGlyphShape.bodyRadius);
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
          size.height * BatteryGlyphShape.capTop,
          capWidth,
          size.height * BatteryGlyphShape.capHeight,
        ),
        Radius.circular(capWidth / 2),
      ),
      Paint()..color = outline,
    );
    final inner = body.deflate(stroke * BatteryGlyphShape.chargeInset);
    final level = fill.clamp(BatteryGlyphShape.minCharge, 1.0);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(inner.left, inner.top, inner.width * level, inner.height),
        Radius.circular(size.height * BatteryGlyphShape.chargeRadius),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_BatteryPainter old) =>
      old.fill != fill || old.outline != outline || old.color != color;
}
