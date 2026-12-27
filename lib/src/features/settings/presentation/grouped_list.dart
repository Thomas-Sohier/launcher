// The list pages of Settings, whose lines share one card (added applications,
// installed ones, game folders) or each have their own (connections): what
// stands above stays put, the lines are built lazily at a fixed height, so a
// long list stays cheap and scrolling to the cursor is exact. Then the pieces
// their sub-pages and lines share.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart' show NavKey;
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class GroupedListPage extends ConsumerStatefulWidget {
  /// The lines share one card.
  const GroupedListPage({
    super.key,
    required this.fixedNav,
    required this.storageKey,
    required this.header,
    required this.rows,
    required this.extent,
    required this.line,
    this.empty,
    this.footer,
    this.footerRow,
  }) : grouped = true;

  /// Each line draws its own card.
  const GroupedListPage.cards({
    super.key,
    required this.fixedNav,
    required this.storageKey,
    required this.header,
    required this.rows,
    required this.extent,
    required this.line,
    this.empty,
  }) : grouped = false,
       footer = null,
       footerRow = null;

  final bool grouped;

  /// Navigation frozen for previews; null follows [settingsNavProvider].
  final SettingsNavState? fixedNav;

  /// Keeps the scroll position across a visit to a sub-page.
  final String storageKey;
  final Widget header;

  /// The navigation row of each line, in the order they are drawn.
  final List<int> rows;
  final double extent;

  /// Content of the line [index] of [rows]; [focused] matters to the lines
  /// that draw their own card.
  final Widget Function(int index, {required bool focused}) line;

  /// Grouped: instead of the card when there is no line. Cards: under the
  /// lines whenever given.
  final Widget? empty;

  /// Under the card, holding the navigation row [footerRow].
  final Widget? footer;
  final int? footerRow;

  @override
  ConsumerState<GroupedListPage> createState() => _GroupedListPageState();
}

class _GroupedListPageState extends ConsumerState<GroupedListPage> {
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(false));
    if (widget.fixedNav == null) {
      ref.listenManual(
        settingsNavProvider.select((n) => n.rowIndex),
        (_, _) =>
            WidgetsBinding.instance.addPostFrameCallback((_) => _follow(true)),
      );
    }
  }

  /// Brings the focused line into view, with half a line of what comes next.
  void _follow(bool animate) {
    if (!mounted || !_scroll.hasClients) return;
    final SettingsNavState nav =
        widget.fixedNav ?? ref.read(settingsNavProvider);
    final row = nav.rowIndex;
    if (row == null) return;
    // Without animation: opened there, not scrolled there.
    final motion = animate
        ? context.motion
        : const LauncherMotion(enabled: false);
    final position = _scroll.position;
    final index = widget.rows.indexOf(row);
    var offset = position.pixels;
    if (row == widget.footerRow) {
      offset = position.maxScrollExtent;
    } else if (index < 0) {
      offset = 0;
    } else {
      final extent = widget.extent;
      final metrics = context.style.settings;
      final gap = widget.grouped
          ? metrics.groupListTopGap
          : metrics.listPadding.top;
      final top = gap + index * extent;
      final highest = top - extent / 2;
      final lowest = top + extent * 1.5 - position.viewportDimension;
      if (offset > highest) offset = highest;
      if (offset < lowest) offset = lowest;
      offset = offset.clamp(0.0, position.maxScrollExtent);
    }
    if (offset == position.pixels) return;
    _scroll.scrollTo(offset, motion: motion);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final metrics = context.style.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: metrics.listHeadingPadding,
          child: SettingsColumn(child: widget.header),
        ),
        Expanded(
          child: LauncherScrollbar(
            controller: _scroll,
            child: LayoutBuilder(
              builder: (context, constraints) => CustomScrollView(
                key: PageStorageKey(widget.storageKey),
                controller: _scroll,
                slivers: widget.grouped
                    ? _groupedSlivers(context, constraints.maxWidth)
                    : _cardSlivers(context),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _lines() => SliverFixedExtentList.builder(
    itemExtent: widget.extent,
    itemCount: widget.rows.length,
    itemBuilder: (context, index) => _LineHost(
      fixedNav: widget.fixedNav,
      row: widget.rows[index],
      builder: ({required focused}) {
        final line = widget.line(index, focused: focused);
        return widget.grouped
            ? GroupedLine(
                focused: focused,
                first: index == 0,
                last: index == widget.rows.length - 1,
                child: line,
              )
            : SettingsColumn(child: line);
      },
    ),
  );

  List<Widget> _cardSlivers(BuildContext context) => [
    SliverPadding(
      padding: context.style.settings.listPadding,
      sliver: _lines(),
    ),
    if (widget.empty case final empty?)
      SliverToBoxAdapter(child: SettingsColumn(child: empty)),
  ];

  List<Widget> _groupedSlivers(BuildContext context, double width) {
    final style = context.style;
    final metrics = style.settings;
    final sides = metrics.groupListPadding(width);
    return [
      SliverToBoxAdapter(child: SizedBox(height: metrics.groupListTopGap)),
      if (widget.rows.isNotEmpty)
        SliverPadding(
          padding: sides,
          sliver: DecoratedSliver(
            decoration: style.surfaces.consoleGroupCard(focused: false),
            sliver: _lines(),
          ),
        )
      else if (widget.empty case final empty?)
        SliverPadding(
          padding: sides,
          sliver: SliverToBoxAdapter(child: empty),
        ),
      if (widget.footer case final footer?)
        SliverPadding(
          padding: sides,
          sliver: SliverToBoxAdapter(
            child: Padding(padding: metrics.groupFooterPadding, child: footer),
          ),
        ),
      SliverToBoxAdapter(child: SizedBox(height: metrics.contentBottomPadding)),
    ];
  }
}

/// Subscribes only to whether this line holds the cursor.
class _LineHost extends ConsumerWidget {
  const _LineHost({
    required this.fixedNav,
    required this.row,
    required this.builder,
  });

  final SettingsNavState? fixedNav;
  final int row;
  final Widget Function({required bool focused}) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = fixedNav;
    final focused = fixed != null
        ? fixed.rowIndex == row
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex == row));
    return Touchable(
      target: TouchItem(TouchArea.settingsRow, row),
      child: builder(focused: focused),
    );
  }
}

/// One line of a grouped card or table: a hairline under it unless it is the
/// last, and its ring drawn over the content, which it does not move.
class GroupedLine extends StatelessWidget {
  const GroupedLine({
    super.key,
    this.focused = false,
    required this.first,
    required this.last,
    this.padding,
    required this.child,
  });

  final bool focused;

  /// Null: the padding of a row of a grouped card.
  final EdgeInsets? padding;
  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Stack(
      children: [
        Padding(
          padding: padding ?? style.settings.groupRowPadding,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            heightFactor: 1,
            child: child,
          ),
        ),
        if (!last)
          const Positioned(left: 0, right: 0, bottom: 0, child: Rule()),
        if (focused)
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: style.surfaces.consoleGroupRow(
                  focused: true,
                  first: first,
                  last: last,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// "← Applications / Moonlight", with a figure or a state at the right end.
/// The way back of the sub-pages; touching it is **B**.
class SettingsBreadcrumb extends StatelessWidget {
  const SettingsBreadcrumb({
    super.key,
    required this.parent,
    required this.title,
    this.trailing,
    this.trailingStyle,
    this.separatorStyle,
  });

  final String parent;
  final String title;
  final String? trailing;

  /// Theme roles replacing the ones of a figure and of the slash.
  final TextStyle? trailingStyle;
  final TextStyle? separatorStyle;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final settings = style.settings;
    return SizedBox(
      height: settings.breadcrumbHeight,
      child: Row(
        children: [
          Touchable(
            target: const TouchKey(NavKey.b),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.arrowLeft,
                  size: settings.rowButtonIconSize,
                  color: colors.textSecondary,
                ),
                SizedBox(width: style.space.xs),
                Text(parent, style: style.text.breadcrumbParent),
              ],
            ),
          ),
          SizedBox(width: style.surfaces.consoleRowGap),
          Text('/', style: separatorStyle ?? style.text.listCount),
          SizedBox(width: style.surfaces.consoleRowGap),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.breadcrumbCurrent,
            ),
          ),
          if (trailing case final trailing?) ...[
            SizedBox(width: style.surfaces.consoleRowGap),
            Text(trailing, style: trailingStyle ?? style.text.listCount),
          ],
        ],
      ),
    );
  }
}

/// A section label with a figure at the right end.
class CountedSectionLabel extends StatelessWidget {
  const CountedSectionLabel({super.key, required this.label, this.count});

  final String label;
  final String? count;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: ConsoleSectionLabel(context.launcher.strings.text(label)),
      ),
      if (count case final count?)
        Text(count, style: context.style.text.listCount),
    ],
  );
}

/// Pieces of a second line, cut by faint dots.
class DottedLine extends StatelessWidget {
  /// Whole pieces, wrapping to the next line when they do not fit.
  const DottedLine(List<Widget> this.parts, {super.key})
    : text = null,
      end = null,
      endStyle = null;

  /// One line: [text], cut to leave room for [end], a figure or an accented
  /// note.
  const DottedLine.cut({
    super.key,
    required String this.text,
    this.end,
    this.endStyle,
  }) : parts = null;

  final List<Widget>? parts;
  final String? text;
  final String? end;
  final TextStyle? endStyle;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    if (parts case final parts?) {
      final connections = style.connections;
      return Wrap(
        spacing: connections.metaGap,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (index, part) in parts.indexed) ...[
            if (index > 0) Text('·', style: connections.dot),
            part,
          ],
        ],
      );
    }
    return Row(
      children: [
        Flexible(
          child: Text(
            text!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.text.consoleRowDescription,
          ),
        ),
        if (end case final end?) ...[
          SizedBox(width: style.settings.metaGap),
          Text('·', style: style.text.listCount),
          SizedBox(width: style.settings.metaGap),
          Text(end, style: endStyle ?? style.text.applicationFigure),
        ],
      ],
    );
  }
}

/// Square button at the end of a line.
class LineButton extends StatelessWidget {
  const LineButton({
    super.key,
    required this.icon,
    required this.target,
    this.filled = false,
  });

  final IconData icon;
  final TouchTarget target;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    return Touchable(
      target: target,
      child: Container(
        width: settings.rowButtonSize,
        height: settings.rowButtonSize,
        decoration: filled ? settings.rowButton : null,
        child: Icon(
          icon,
          size: settings.rowButtonIconSize,
          color: style.colors.muted,
        ),
      ),
    );
  }
}
