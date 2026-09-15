import 'package:flutter/material.dart';

import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

/// A controller glyph used by the footer and modal hints.
class ControllerButtonGlyph extends StatelessWidget {
  const ControllerButtonGlyph({
    super.key,
    required this.label,
    required this.theme,
    required this.unit,
  });

  final String label;
  final LauncherTheme theme;
  final double unit;

  @override
  Widget build(BuildContext context) => Container(
        width: theme.settings.hintButtonSize * unit,
        height: theme.settings.hintButtonSize * unit,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(
            color: theme.onSurface,
            width: theme.settings.hintButtonBorderWidth * unit,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: theme
              .scaledTextStyle(
                theme.material.textTheme.bodyMedium,
                unit,
                theme.onSurface,
                weight: FontWeight.w700,
              )
              .copyWith(height: 1),
        ),
      );
}

/// A label pairing a controller glyph with its translated action.
class ControllerHint extends StatelessWidget {
  const ControllerHint({
    super.key,
    required this.button,
    required this.label,
    required this.theme,
    required this.unit,
  });

  final String button;
  final String label;
  final LauncherTheme theme;
  final double unit;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ControllerButtonGlyph(label: button, theme: theme, unit: unit),
          SizedBox(width: theme.settings.hintGap * unit),
          Text(
            label,
            style: theme.scaledTextStyle(
              theme.material.textTheme.bodyMedium,
              unit,
              theme.onSurface,
            ),
          ),
        ],
      );
}

/// Shared footer shell. Settings and Controllers use the same dimensions,
/// alignment, background and divider so the action hints do not drift apart.
class ControllerHintBar extends StatelessWidget {
  const ControllerHintBar({
    super.key,
    required this.theme,
    required this.unit,
    required this.children,
  });

  final LauncherTheme theme;
  final double unit;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
        height: theme.settings.footerHeight * unit,
        padding: EdgeInsets.symmetric(
          horizontal: theme.settings.footerHorizontalPadding * unit,
        ),
        decoration: BoxDecoration(
          color: theme.settings.footer,
          border: Border(top: BorderSide(color: theme.settings.divider)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: children,
        ),
      );
}
