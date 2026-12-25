// A QR code to scan from the screen: always dark on light, whatever the
// theme, and whole pixels per module so that a phone reads it at once.

import 'package:launcher_ui/src/qr/qr_code.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:material_ui/material_ui.dart';

class QrCodeView extends StatefulWidget {
  const QrCodeView({super.key, required this.data, required this.label});

  /// At most [QrCode.maxBytes] long.
  final String data;

  /// What it is, for a screen reader.
  final String label;

  @override
  State<QrCodeView> createState() => _QrCodeViewState();
}

class _QrCodeViewState extends State<QrCodeView> {
  late QrCode _code = QrCode.encode(widget.data);

  @override
  void didUpdateWidget(QrCodeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data) _code = QrCode.encode(widget.data);
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Semantics(
      label: widget.label,
      image: true,
      child: Container(
        width: style.modal.qrCodeSize,
        height: style.modal.qrCodeSize,
        decoration: style.surfaces.qrCode,
        child: CustomPaint(painter: _QrPainter(_code, style.colors.codeInk)),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.code, this.ink);

  final QrCode code;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final modules = code.size + 2 * QrCode.quietZone;
    final module = (size.shortestSide / modules).floorToDouble();
    final start = ((size.shortestSide - module * code.size) / 2)
        .floorToDouble();
    final paint = Paint()
      ..color = ink
      ..isAntiAlias = false;
    for (var row = 0; row < code.size; row++) {
      for (var column = 0; column < code.size; column++) {
        if (!code.isDark(row, column)) continue;
        canvas.drawRect(
          Rect.fromLTWH(
            start + column * module,
            start + row * module,
            module,
            module,
          ),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) =>
      oldDelegate.code != code || oldDelegate.ink != ink;
}
