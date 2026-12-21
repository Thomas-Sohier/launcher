// Layer 5 — the shared shell of every modal (Power, Guide, Options, ...).
// It must be mounted under `LauncherStyleScope.modal`.
//
// Graphite panel over a dark scrim, a header closed by a rule, a body, and the
// button hints inside the panel. Each modal only supplies its own header, body
// and hints; the choice rows are `ModalMenuItem`.

import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';
import 'package:switch_launcher/src/shared/widgets/rule.dart';

class ModalPanel extends StatelessWidget {
  const ModalPanel({
    super.key,
    this.panelKey,
    required this.header,
    required this.body,
    required this.hints,
  });

  /// Key of the panel container itself (tests look it up).
  final Key? panelKey;
  final Widget header;
  final List<Widget> body;
  final List<ControllerHint> hints;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    return ColoredBox(
      color: style.colors.scrim,
      child: Center(
        child: Container(
          key: panelKey,
          width: modal.panelWidth,
          decoration: style.surfaces.panel,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const Rule(),
              ...body,
              SizedBox(height: modal.itemInset),
              ModalHintFooter(hints: hints),
            ],
          ),
        ),
      ),
    );
  }
}

/// Header row: [leading] (an icon by default), then [title] (or any [content]).
class ModalHeader extends StatelessWidget {
  const ModalHeader({
    super.key,
    this.icon,
    this.iconColor,
    this.leading,
    this.title,
    this.content,
  }) : assert(icon != null || leading != null),
       assert(title != null || content != null);

  final IconData? icon;
  final Color? iconColor;
  final Widget? leading;
  final String? title;
  final Widget? content;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    return Padding(
      padding: modal.headerPadding,
      child: Row(
        children: [
          leading ??
              Icon(
                icon,
                color: iconColor ?? style.colors.accent,
                size: modal.headerIconSize,
              ),
          SizedBox(width: modal.headerIconGap),
          Expanded(
            child:
                content ??
                Text(
                  title!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.dialogTitle,
                ),
          ),
        ],
      ),
    );
  }
}

/// One focusable choice row. The caller owns the `select` on its provider and
/// passes the resulting [highlighted].
class ModalMenuItem extends StatelessWidget {
  const ModalMenuItem({
    super.key,
    required this.icon,
    required this.label,
    required this.highlighted,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final bool highlighted;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    return Padding(
      padding: modal.itemMargin,
      child: FocusFrame(
        active: highlighted,
        radius: style.radii.small,
        child: AnimatedContainer(
          duration: modal.animation,
          curve: Curves.easeOutCubic,
          height: modal.itemHeight,
          padding: modal.itemPadding,
          decoration: style.surfaces.menuRow(focused: highlighted),
          child: Row(
            children: [
              Icon(
                icon,
                color: destructive
                    ? style.colors.danger
                    : style.colors.onSurface,
                size: modal.itemIconSize,
              ),
              SizedBox(width: modal.itemIconGap),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.menuItem,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
