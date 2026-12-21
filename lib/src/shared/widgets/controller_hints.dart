import 'package:flutter/material.dart';

import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';

/// A controller glyph used by the footer and modal hints: a filled disc with
/// the button letter cut out, or a rounded pill for shoulder buttons.
class ControllerButtonGlyph extends StatelessWidget {
  const ControllerButtonGlyph({
    super.key,
    required this.label,
    required this.unit,
  });

  final String label;
  final double unit;

  static const _shoulders = {'L', 'R', 'ZL', 'ZR'};

  /// Label of the D-pad's left and right, drawn as a pair of chevrons: the
  /// arrow characters are missing from the UI font.
  static const leftRight = '←→';

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final size = theme.settings.hintButtonSize * unit;
    final shoulder = _shoulders.contains(label) || label == leftRight;
    return Container(
      width: shoulder ? size * 1.45 : size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.onSurface,
        borderRadius: BorderRadius.circular(shoulder ? size * .32 : size / 2),
      ),
      child: label == leftRight
          ? Icon(Icons.code_rounded, size: size * .8, color: theme.background)
          : Text(
              label,
              textAlign: TextAlign.center,
              style: theme
                  .scaledTextStyle(
                    theme.material.textTheme.bodyMedium,
                    unit * (label.length > 1 ? .78 : .92),
                    theme.background,
                    weight: FontWeight.w800,
                  )
                  .copyWith(height: 1),
            ),
    );
  }
}

/// A label pairing a controller glyph with its translated action.
class ControllerHint extends StatelessWidget {
  const ControllerHint({
    super.key,
    required this.button,
    required this.label,
    required this.unit,
  });

  final String button;
  final String label;
  final double unit;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final hint = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ControllerButtonGlyph(label: button, unit: unit),
        SizedBox(width: theme.settings.hintGap * unit),
        Text(
          label,
          style: theme.scaledTextStyle(
            theme.material.textTheme.bodyLarge,
            unit,
            theme.onSurface,
          ),
        ),
      ],
    );
    // A drawn button is pressed by touching it: B is the way back on a touch
    // screen.
    final key = navKeyForHint(button);
    if (key == null) return hint;
    return Touchable(target: TouchKey(key), child: hint);
  }
}

/// Footer of a modal panel: the B/A hints under a divider, inside the panel.
///
/// Every modal draws its hints here rather than under the panel: in the
/// fallback composition (no gtk-layer-shell) the home, its dock included, is
/// still behind the modal, and floating hints crossed the dock pills.
class ModalHintFooter extends StatelessWidget {
  const ModalHintFooter({super.key, required this.unit, required this.hints});

  final double unit;
  final List<ControllerHint> hints;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    final tokens = theme.overlay;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ColoredBox(
          color: theme.divider,
          child: SizedBox(height: unit.clamp(1.0, 2.0), width: double.infinity),
        ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: tokens.headerHorizontalPadding * unit,
            vertical: tokens.headerVerticalPadding * unit * .7,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              for (final (index, hint) in hints.indexed) ...[
                if (index > 0)
                  SizedBox(width: tokens.itemHorizontalPadding * unit),
                hint,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Shared footer shell. Settings and Controllers use the same dimensions,
/// alignment, background and divider so the action hints do not drift apart.
class ControllerHintBar extends StatelessWidget {
  const ControllerHintBar({
    super.key,
    required this.unit,
    required this.children,
  });

  final double unit;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = context.launcher.theme;
    return Container(
      height: theme.settings.footerHeight * unit,
      margin: EdgeInsets.symmetric(
        horizontal: theme.settings.footerHorizontalPadding * unit * .5,
      ),
      padding: EdgeInsets.symmetric(
        horizontal: theme.settings.footerHorizontalPadding * unit * .5,
      ),
      decoration: BoxDecoration(
        color: theme.settings.footer,
        border: Border(top: BorderSide(color: theme.settings.divider)),
      ),
      child: Row(mainAxisAlignment: MainAxisAlignment.end, children: children),
    );
  }
}
