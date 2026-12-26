import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/touch/touch_input.dart';
import 'package:launcher_ui/src/widgets/console_controls.dart';
import 'package:launcher_ui/src/widgets/content_switcher.dart';
import 'package:launcher_ui/src/widgets/rule.dart';
import 'package:material_ui/material_ui.dart';

/// A controller glyph used by the footer and modal hints, unified on the
/// subtle pill/circle [ConsoleGlyph] design.
class ControllerButtonGlyph extends StatelessWidget {
  const ControllerButtonGlyph({super.key, required this.label});

  final String label;

  /// Label of the D-pad's left and right, drawn as a pair of chevrons: the
  /// arrow characters are missing from the UI font.
  static const leftRight = '←→';

  /// The D-pad's up and down, drawn the same way for the same reason.
  static const upDown = '↕';

  @override
  Widget build(BuildContext context) => ConsoleGlyph(label: label);
}

/// A label pairing a controller glyph with its translated action.
class ControllerHint extends StatelessWidget {
  const ControllerHint({super.key, required this.button, required this.label});

  final String button;
  final String label;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final hint = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ControllerButtonGlyph(label: button),
        SizedBox(width: style.surfaces.consoleSmallGap * 1.5),
        // A hint whose action changes says so with a short fade.
        ContentSwitcher(
          value: label,
          direction: 0,
          from: .25,
          child: Text(label, style: style.text.consoleRowDescription),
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
/// fallback composition (no overlay window) the home, its dock included, is
/// still behind the modal, and floating hints crossed the dock pills.
class ModalHintFooter extends StatelessWidget {
  const ModalHintFooter({super.key, required this.hints});

  final List<ControllerHint> hints;

  @override
  Widget build(BuildContext context) {
    final modal = context.style.modal;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Rule(),
        Padding(
          padding: modal.footerPadding,
          // Shrinks rather than overflows when a panel has many hints.
          child: SizedBox(
            width: double.infinity,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (index, hint) in hints.indexed) ...[
                    if (index > 0) SizedBox(width: modal.hintGap),
                    hint,
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Shared footer shell. Settings and Controllers use the same dimensions,
/// alignment, background and divider so the action hints do not drift apart.
class ControllerHintBar extends StatelessWidget {
  const ControllerHintBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final margin = style.settings.footerHorizontalPadding * .5;
    return Container(
      height: style.settings.footerHeight,
      margin: EdgeInsets.symmetric(horizontal: margin),
      padding: EdgeInsets.symmetric(horizontal: margin),
      decoration: style.surfaces.footerBar,
      child: Row(mainAxisAlignment: MainAxisAlignment.end, children: children),
    );
  }
}
