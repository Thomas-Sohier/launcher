// Interactive overscan calibration overlay: four corner alignment brackets
// inset by the live safe-area fraction, plus a centred readout card.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/models/overscan_calibration_state.dart';
import 'package:switch_launcher/src/shared/modal/modal_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

final overscanCalibrationProvider =
    modalSliceProvider<OverscanCalibrationState>();

class OverscanCalibrationDialog extends ConsumerWidget {
  const OverscanCalibrationDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final calibration = ref.watch(overscanCalibrationProvider);
    if (calibration == null) return const SizedBox.shrink();
    return ModalScope(builder: (context) => _overlay(context, calibration));
  }

  Widget _overlay(BuildContext context, OverscanCalibrationState calibration) {
    final style = context.style;
    final modal = style.modal;
    final strings = context.launcher.strings;
    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(color: style.colors.scrim),
        IgnorePointer(
          child: CustomPaint(
            painter: _OverscanBracketsPainter(
              fraction: calibration.fraction,
              color: style.colors.accent,
              bracketLength: modal.overscanBracketLength,
              strokeWidth: modal.overscanBracketThickness,
            ),
          ),
        ),
        Center(
          child: ModalPanel(
            panelKey: const ValueKey('overscan-calibration-dialog'),
            header: ModalHeader(
              icon: LucideIcons.maximize,
              title: strings.text('Overscan calibration'),
            ),
            body: [
              Padding(
                padding: modal.messagePadding,
                child: Text(
                  strings.text(
                    'Adjust the margin until the corner brackets touch the '
                    'visible edges of your screen.',
                  ),
                  textAlign: TextAlign.center,
                  style: style.text.bodyMuted,
                ),
              ),
              Padding(
                padding: modal.messagePadding,
                child: Center(
                  child: Text(
                    calibration.formattedPercent,
                    style: style.text.launchTitle,
                  ),
                ),
              ),
            ],
            hints: [
              const ControllerHint(button: '←/→', label: '±0.5 %'),
              const ControllerHint(button: 'L/R', label: '±2 %'),
              ControllerHint(button: 'X', label: strings.text('Reset')),
              ControllerHint(button: 'A', label: strings.text('Save')),
              ControllerHint(button: 'B', label: strings.text('Cancel')),
            ],
          ),
        ),
      ],
    );
  }
}

class _OverscanBracketsPainter extends CustomPainter {
  const _OverscanBracketsPainter({
    required this.fraction,
    required this.color,
    required this.bracketLength,
    required this.strokeWidth,
  });

  final double fraction;
  final Color color;
  final double bracketLength;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final insetX = size.width * fraction;
    final insetY = size.height * fraction;
    final left = insetX;
    final top = insetY;
    final right = size.width - insetX;
    final bottom = size.height - insetY;
    final len = bracketLength;

    final paint = Paint()
      ..color = color
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.square;

    final path = Path()
      // Top-left
      ..moveTo(left, top + len)
      ..lineTo(left, top)
      ..lineTo(left + len, top)
      // Top-right
      ..moveTo(right - len, top)
      ..lineTo(right, top)
      ..lineTo(right, top + len)
      // Bottom-left
      ..moveTo(left, bottom - len)
      ..lineTo(left, bottom)
      ..lineTo(left + len, bottom)
      // Bottom-right
      ..moveTo(right - len, bottom)
      ..lineTo(right, bottom)
      ..lineTo(right, bottom - len);

    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _OverscanBracketsPainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.color != color ||
      oldDelegate.bracketLength != bracketLength ||
      oldDelegate.strokeWidth != strokeWidth;
}
