// Keeps the window of a view that has nothing to show up to date.
//
// Flutter sends no picture for an empty view, and the GTK window then keeps the
// last one: a menu closed long ago shows up again when the window does.

import 'package:flutter/widgets.dart';
import 'package:launcher_ui/src/theme/launcher_colors.dart';

/// Draws one invisible pixel under [child], so there is always a picture.
class SurfaceTrace extends StatelessWidget {
  const SurfaceTrace({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(painter: const _TracePainter(), child: child);
}

class _TracePainter extends CustomPainter {
  const _TracePainter();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Offset.zero & const Size.square(1),
    Paint()..color = LauncherColors.surfaceTrace,
  );

  @override
  bool shouldRepaint(_TracePainter oldDelegate) => false;
}
