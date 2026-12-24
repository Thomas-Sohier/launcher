// Full-height 1-line level slider for the quick menu: icon, label and value
// sit inside the bar itself, with dynamic contrast flipping dark over the
// accent fill and light over the empty track via a single-pass ShaderMask.

import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:material_ui/material_ui.dart';

class FilledLevelBar extends StatelessWidget {
  const FilledLevelBar({
    super.key,
    required this.fraction,
    required this.icon,
    required this.label,
    required this.valueText,
    required this.focused,
    this.blocked = false,
    this.detail,
  });

  /// Current level in `0..1`.
  final double fraction;
  final IconData icon;
  final String label;
  final String valueText;
  final bool focused;
  final bool blocked;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final clamped = fraction.clamp(0.0, 1.0);

    Widget buildForeground(Color color) => Padding(
      padding: modal.quickBarPadding,
      child: Row(
        children: [
          Icon(icon, color: color, size: modal.quickRowIconSize),
          SizedBox(width: modal.quickRowIconGap),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.quickRowLabel.copyWith(color: color),
            ),
          ),
          SizedBox(width: modal.quickRowIconGap),
          Text(
            valueText,
            maxLines: 1,
            style: style.text.quickBarValue.copyWith(color: color),
          ),
        ],
      ),
    );

    final bar = SizedBox(
      height: modal.quickBarHeight,
      child: ClipRRect(
        borderRadius: style.radii.borderSmall,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: clamped),
          duration: context.motion.medium,
          curve: context.motion.standard,
          builder: (context, level, _) {
            final fgColor = blocked
                ? style.colors.onSurfaceDisabled
                : level >= 1
                ? style.colors.onAccent
                : style.colors.onSurface;
            final foreground = buildForeground(fgColor);
            final content = level > 0 && level < 1
                ? ShaderMask(
                    blendMode: BlendMode.srcIn,
                    shaderCallback: (bounds) =>
                        style.surfaces.quickSliderTextShader(
                          bounds,
                          fraction: level,
                          blocked: blocked,
                        ),
                    child: buildForeground(style.colors.onSurface),
                  )
                : foreground;

            return Stack(
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: style.surfaces.quickSliderTrack(focused: focused),
                ),
                if (level > 0)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FractionallySizedBox(
                      widthFactor: level,
                      heightFactor: 1,
                      child: DecoratedBox(
                        decoration: style.surfaces.quickSliderFill(
                          blocked: blocked,
                        ),
                      ),
                    ),
                  ),
                content,
              ],
            );
          },
        ),
      ),
    );

    if (detail == null) return bar;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        bar,
        SizedBox(height: modal.quickBarDetailGap),
        Padding(
          padding: modal.quickBarPadding,
          child: Text(detail!, style: style.text.itemDetail),
        ),
      ],
    );
  }
}
