// Layer 5 — the shared shell of every modal (Power, Guide, Options, ...).
// It must be mounted under `LauncherStyleScope.modal`.
//
// Graphite panel over a dark scrim, a header closed by a rule, a body, and the
// button hints inside the panel. Each modal only supplies its own header, body
// and hints; the choice rows are `ModalMenuItem`.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';
import 'package:switch_launcher/src/shared/widgets/rule.dart';

/// Mounts [LauncherStyleScope.modal] and hands the scoped context to [builder]
/// (the scope is only readable below itself).
class ModalScope extends StatelessWidget {
  const ModalScope({super.key, required this.builder});

  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) =>
      LauncherStyleScope.modal(child: Builder(builder: builder));
}

/// Veil over the screen with [child] aligned on it.
class ModalScrim extends StatelessWidget {
  const ModalScrim({
    super.key,
    this.color,
    this.alignment = Alignment.center,
    required this.child,
  });

  /// Defaults to the modal scrim.
  final Color? color;
  final AlignmentGeometry alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: color ?? context.style.colors.scrim,
    child: Align(alignment: alignment, child: child),
  );
}

class ModalPanel extends StatelessWidget {
  const ModalPanel({
    super.key,
    this.panelKey,
    this.side = false,
    required this.header,
    required this.body,
    required this.hints,
  });

  /// Key of the panel container itself (tests look it up).
  final Key? panelKey;

  /// Full-height panel on the right edge (quick menu) instead of a centred one.
  final bool side;
  final Widget header;
  final List<Widget> body;
  final List<ControllerHint> hints;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    final footer = ModalHintFooter(hints: hints);
    return ModalScrim(
      alignment: side ? Alignment.centerRight : Alignment.center,
      child: Container(
        key: panelKey,
        width: side ? modal.sidePanelWidth : modal.panelWidth,
        height: side ? double.infinity : null,
        decoration: side ? style.surfaces.sidePanel : style.surfaces.panel,
        child: Column(
          mainAxisSize: side ? MainAxisSize.max : MainAxisSize.min,
          crossAxisAlignment: side
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.stretch,
          children: [
            header,
            const Rule(),
            ...body,
            if (side) ...[
              const Spacer(),
              footer,
              SizedBox(height: modal.itemInset),
            ] else ...[
              SizedBox(height: modal.itemInset),
              footer,
            ],
          ],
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

/// Binary prompt body shared by the Power and session-switch confirmations:
/// warning header, [message], then one [ModalMenuItem] per choice. The caller
/// owns the selection through [isSelected] (a `ref.watch(provider.select(..))`).
class ModalConfirmDialog<T extends Object> extends StatelessWidget {
  const ModalConfirmDialog({
    super.key,
    required this.panelKey,
    required this.title,
    this.titleColor,
    required this.message,
    required this.choices,
    required this.iconOf,
    required this.labelOf,
    required this.destructive,
    required this.isSelected,
    required this.cancelLabel,
    required this.okLabel,
  });

  final Key panelKey;
  final String title;

  /// Header glyph colour (accent when null).
  final Color? titleColor;
  final String message;
  final List<T> choices;
  final IconData Function(T choice) iconOf;
  final String Function(T choice) labelOf;
  final T destructive;
  final bool Function(WidgetRef ref, T choice) isSelected;
  final String cancelLabel;
  final String okLabel;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return ModalPanel(
      panelKey: panelKey,
      header: ModalHeader(
        icon: Icons.warning_amber_rounded,
        iconColor: titleColor,
        title: title,
      ),
      body: [
        Padding(
          padding: style.modal.messagePadding,
          child: Text(message, style: style.text.bodyMuted),
        ),
        for (final choice in choices)
          Touchable(
            target: TouchItem(TouchArea.choice, choice),
            child: Consumer(
              builder: (context, ref, _) => ModalMenuItem(
                icon: iconOf(choice),
                label: labelOf(choice),
                highlighted: isSelected(ref, choice),
                destructive: choice == destructive,
              ),
            ),
          ),
      ],
      hints: [
        ControllerHint(button: 'B', label: cancelLabel),
        ControllerHint(button: 'A', label: okLabel),
      ],
    );
  }
}
