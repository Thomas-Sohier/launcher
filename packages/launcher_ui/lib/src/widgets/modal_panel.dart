// Layer 5 — the shared shell of every modal (Power, Guide, Options, ...).
// It must be mounted under `LauncherStyleScope.modal`.
//
// Graphite panel over a dark scrim, a header closed by a rule, a body, and the
// button hints inside the panel. Each modal only supplies its own header, body
// and hints; the choice rows are `ModalMenuItem`.

import 'dart:ui';

import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/theme/lucide_icons.dart';
import 'package:launcher_ui/src/theme/modal_style.dart';
import 'package:launcher_ui/src/touch/touch_input.dart';
import 'package:launcher_ui/src/widgets/console_controls.dart';
import 'package:launcher_ui/src/widgets/controller_hints.dart';
import 'package:launcher_ui/src/widgets/rule.dart';
import 'package:material_ui/material_ui.dart';

/// Mounts [LauncherStyleScope.modal] and hands the scoped context to [builder]
/// (the scope is only readable below itself).
class ModalScope extends StatelessWidget {
  const ModalScope({super.key, this.designHeight, required this.builder});

  /// Height of a tall panel at the reference unit: the unit is lowered when it
  /// would not fit the screen (large interface size on a small one).
  final double? designHeight;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) => LauncherStyleScope.modal(
    child: Builder(
      builder: switch (designHeight) {
        null => builder,
        final designHeight => (context) => LauncherStyleScope(
          unit: ModalStyle.fitting(
            context.style.unit,
            MediaQuery.sizeOf(context).height,
            designHeight,
          ),
          child: Builder(builder: builder),
        ),
      },
    ),
  );
}

/// Veil over the screen with [child] aligned on it.
class ModalScrim extends StatelessWidget {
  const ModalScrim({
    super.key,
    this.color,
    this.alignment = Alignment.center,
    this.entrance,
    this.blur = false,
    required this.child,
  });

  /// Blurs what is behind the veil.
  final bool blur;

  /// Fades the veil in (the panel over it animates itself).
  final Animation<double>? entrance;

  /// Defaults to the modal scrim.
  final Color? color;
  final AlignmentGeometry alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final sigma = context.style.modal.backdropBlur;
    Widget veil = ColoredBox(color: color ?? context.style.colors.scrim);
    if (blur) {
      veil = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: veil,
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        if (entrance case final entrance?)
          FadeTransition(opacity: entrance, child: veil)
        else
          veil,
        Align(alignment: alignment, child: child),
      ],
    );
  }
}

/// Where a panel sits: a centred dialog, or full height against an edge (the
/// Guide on the left, the quick menu on the right).
enum ModalPlacement { center, left, right }

class ModalPanel extends StatefulWidget {
  const ModalPanel({
    super.key,
    this.panelKey,
    this.placement = ModalPlacement.center,
    this.statusStrip,
    this.sideRail,
    required this.header,
    this.subHeader,
    required this.body,
    this.bodyPadding,
    this.fillBody = false,
    this.narrow = false,
    this.hints = const [],
    this.footer,
  });

  /// Key of the panel container itself (tests look it up).
  final Key? panelKey;

  /// On a side placement the body scrolls when it is taller than the screen
  /// (large interface size on a small one).
  final ModalPlacement placement;

  /// Slot above the header of a side panel, for a status strip.
  final Widget? statusStrip;

  /// Vertical rail on the left edge of a side panel (below [statusStrip]), for
  /// the quick menu's L/R icon tabs. Makes the panel the quick drawer: its own
  /// width, [header] scrolling with the body, [footer] under the rail too.
  final Widget? sideRail;
  final Widget header;

  /// Fixed slot rendered below [header] and above the body rule (e.g. tabs).
  final Widget? subHeader;
  final List<Widget> body;

  /// Optional padding applied inside the scrollable body of a side panel so
  /// the first item's focus frame never clips against the header rule.
  final EdgeInsets? bodyPadding;

  /// On a side placement, stretches the body column to at least the viewport
  /// height so an `Expanded` section fills the remaining space down to the
  /// footer while still scrolling on small screens.
  final bool fillBody;

  /// A centred dialog with short rows (Power, confirmations).
  final bool narrow;
  final List<ControllerHint> hints;

  /// Replaces the [ModalHintFooter] of [hints], for hints that follow the
  /// cursor on their own.
  final Widget? footer;

  @override
  State<ModalPanel> createState() => _ModalPanelState();
}

/// Coming in: a centred dialog fades and grows a little, a side panel slides
/// from its edge; the veil fades with it.
class _ModalPanelState extends State<ModalPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this);
  late final CurvedAnimation _entrance = CurvedAnimation(
    parent: _controller,
    curve: const LauncherMotion().standard,
  );
  var _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final motion = context.motion;
    if (!motion.enabled) {
      _controller.value = 1;
    } else if (!_started) {
      _controller
        ..duration = motion.slow
        ..forward();
    }
    _started = true;
  }

  @override
  void dispose() {
    _entrance.dispose();
    _controller.dispose();
    super.dispose();
  }

  Widget _enter(Widget panel) {
    if (widget.placement == ModalPlacement.center) {
      return FadeTransition(
        opacity: _entrance,
        child: ScaleTransition(
          scale: Tween<double>(
            begin: context.style.modal.entranceScale,
            end: 1,
          ).animate(_entrance),
          child: panel,
        ),
      );
    }
    return SlideTransition(
      position: Tween<Offset>(
        begin: Offset(widget.placement == ModalPlacement.left ? -1 : 1, 0),
        end: Offset.zero,
      ).animate(_entrance),
      child: panel,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ModalPanel(
      :panelKey,
      :placement,
      :statusStrip,
      :sideRail,
      :header,
      :subHeader,
      :body,
      :bodyPadding,
      :fillBody,
      :hints,
    ) = widget;
    final style = context.style;
    final modal = style.modal;
    final side = placement != ModalPlacement.center;
    if (!side) return _dialog(context);
    final footer = widget.footer ?? ModalHintFooter(hints: hints);
    final bodyColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: body,
    );
    final paddedBody = bodyPadding == null
        ? bodyColumn
        : Padding(padding: bodyPadding, child: bodyColumn);
    return ModalScrim(
      alignment: switch (placement) {
        ModalPlacement.center => Alignment.center,
        ModalPlacement.left => Alignment.centerLeft,
        ModalPlacement.right => Alignment.centerRight,
      },
      color: sideRail == null ? null : style.colors.scrimQuick,
      entrance: _entrance,
      child: _enter(
        Container(
          key: panelKey,
          width: sideRail == null
              ? modal.sidePanelWidth
              : modal.quickDrawerWidth(MediaQuery.sizeOf(context).width),
          height: double.infinity,
          decoration: sideRail == null
              ? style.surfaces.sidePanel
              : style.surfaces.quickDrawer,
          child: sideRail != null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (statusStrip != null)
                      DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: style.surfaces.quickStrip,
                        child: statusStrip,
                      ),
                    Expanded(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          sideRail,
                          Expanded(
                            child: SingleChildScrollView(
                              padding: bodyPadding,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [header, ?subHeader, ...body],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    footer,
                  ],
                )
              : Column(
                  children: [
                    ?statusStrip,
                    header,
                    ?subHeader,
                    const Rule(),
                    if (fillBody)
                      Expanded(
                        child: CustomScrollView(
                          slivers: [
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: paddedBody,
                            ),
                          ],
                        ),
                      )
                    else
                      Expanded(child: SingleChildScrollView(child: paddedBody)),
                    footer,
                    SizedBox(height: modal.itemInset),
                  ],
                ),
        ),
      ),
    );
  }

  /// A centred dialog: as tall as its content, which scrolls only when the
  /// screen is too short for it.
  Widget _dialog(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    return ModalScrim(
      entrance: _entrance,
      blur: true,
      child: _enter(
        Container(
          key: widget.panelKey,
          width: widget.narrow ? modal.narrowPanelWidth : modal.panelWidth,
          clipBehavior: Clip.antiAlias,
          decoration: style.surfaces.panel,
          foregroundDecoration: style.surfaces.panelOutline,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              widget.header,
              ?widget.subHeader,
              const Rule(),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...widget.body,
                      SizedBox(height: modal.dialogInset),
                    ],
                  ),
                ),
              ),
              widget.footer ?? DialogHintBar(hints: widget.hints),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bar closing a centred dialog: its hints, on the right.
class DialogHintBar extends StatelessWidget {
  const DialogHintBar({super.key, required this.hints});

  final List<ControllerHint> hints;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    return Container(
      height: modal.dialogFooterHeight,
      padding: modal.dialogFooterPadding,
      decoration: style.surfaces.footerBar,
      alignment: Alignment.centerRight,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (index, hint) in hints.indexed) ...[
              if (index > 0) SizedBox(width: modal.dialogHintGap),
              hint,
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
    this.padding,
    this.gap,
  }) : assert(icon != null || leading != null),
       assert(title != null || content != null);

  final IconData? icon;
  final Color? iconColor;
  final Widget? leading;
  final String? title;
  final Widget? content;

  /// [ModalStyle.headerPadding] when null.
  final EdgeInsets? padding;

  /// After [leading]; [ModalStyle.headerIconGap] when null.
  final double? gap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    return Padding(
      padding: padding ?? modal.headerPadding,
      child: Row(
        children: [
          leading ??
              Icon(
                icon,
                color: iconColor ?? style.colors.accent,
                size: modal.headerIconSize,
              ),
          SizedBox(width: gap ?? modal.headerIconGap),
          Expanded(
            child:
                content ??
                Text(
                  title!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleHeaderTitle,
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
    this.icon,
    this.leading,
    required this.label,
    this.detail,
    required this.highlighted,
    this.destructive = false,
  }) : assert(icon != null || leading != null);

  final IconData? icon;

  /// Replaces the icon (an application cover).
  final Widget? leading;
  final String label;

  /// Secondary line under the label.
  final String? detail;

  final bool highlighted;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    return Padding(
      padding: modal.itemMargin,
      child: ConsoleCard(
        focused: highlighted,
        child: Row(
          children: [
            leading ??
                Icon(
                  icon,
                  color: destructive
                      ? style.colors.danger
                      : style.colors.rowIcon,
                  size: modal.itemIconSize,
                ),
            SizedBox(width: modal.itemIconGap),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowLabel.copyWith(
                      color: destructive
                          ? style.colors.dangerText
                          : style.colors.rowLabel,
                    ),
                  ),
                  if (detail case final detail?)
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleRowDescription,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Binary prompt body shared by the Power and session-switch confirmations:
/// warning header, [message], then one [ModalMenuItem] per choice. The caller
/// owns the selection through [choiceBuilder]: it calls `item` with whether
/// the choice is highlighted, from whatever it watches, so that moving the
/// cursor rebuilds the rows only.
class ModalConfirmDialog<T extends Object> extends StatelessWidget {
  const ModalConfirmDialog({
    super.key,
    required this.panelKey,
    this.icon = LucideIcons.triangleAlert,
    required this.title,
    this.titleColor,
    required this.message,
    required this.choices,
    required this.iconOf,
    required this.labelOf,
    this.destructive,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.choiceBuilder,
  });

  final Key panelKey;
  final IconData icon;
  final String title;

  /// Header glyph colour (accent when null).
  final Color? titleColor;
  final String message;
  final List<T> choices;
  final IconData Function(T choice) iconOf;
  final String Function(T choice) labelOf;

  /// The choice drawn in the danger colour, if any.
  final T? destructive;

  /// Labels of the B and A hints.
  final String cancelLabel;
  final String confirmLabel;
  final Widget Function(
    BuildContext context,
    T choice,
    Widget Function({required bool highlighted}) item,
  )
  choiceBuilder;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return ModalPanel(
      panelKey: panelKey,
      header: ModalHeader(icon: icon, iconColor: titleColor, title: title),
      body: [
        Padding(
          padding: style.modal.messagePadding,
          child: Text(message, style: style.text.consoleMessage),
        ),
        for (final choice in choices)
          Touchable(
            target: TouchItem(TouchArea.choice, choice),
            child: Builder(
              builder: (context) => choiceBuilder(
                context,
                choice,
                ({required highlighted}) => ModalMenuItem(
                  icon: iconOf(choice),
                  label: labelOf(choice),
                  highlighted: highlighted,
                  destructive: choice == destructive,
                ),
              ),
            ),
          ),
      ],
      hints: [
        ControllerHint(button: 'B', label: cancelLabel),
        ControllerHint(button: 'A', label: confirmLabel),
      ],
    );
  }
}

/// Read-only line of a panel: a muted [label], then its [value].
class ModalDetailLine extends StatelessWidget {
  const ModalDetailLine(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final modal = style.modal;
    return Padding(
      padding: modal.detailLinePadding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: modal.detailLabelWidth,
            child: Text(label, style: style.text.consoleDetailLabel),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleDetailValue,
            ),
          ),
        ],
      ),
    );
  }
}
