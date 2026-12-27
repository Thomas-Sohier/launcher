// A page whose lines share one card (added applications, installed ones, game
// folders): what stands above stays put, the lines are built lazily at a fixed
// height, so a long list stays cheap and scrolling to the cursor is exact.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart' show NavKey;
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class GroupedListPage extends ConsumerStatefulWidget {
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
  });

  /// Navigation frozen for previews; null follows [settingsNavProvider].
  final SettingsNavState? fixedNav;

  /// Keeps the scroll position across a visit to a sub-page.
  final String storageKey;
  final Widget header;

  /// The navigation row of each line, in the order they are drawn.
  final List<int> rows;
  final double extent;

  /// Content of the line [index] of [rows].
  final Widget Function(int index) line;

  /// Instead of the card when there is no line.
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
      final top = context.style.settings.groupListTopGap + index * extent;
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
    final style = context.style;
    final metrics = style.settings;
    final count = widget.rows.length;
    final empty = widget.empty;
    final footer = widget.footer;
    return LayoutBuilder(
      builder: (context, constraints) {
        final sides = metrics.groupListPadding(constraints.maxWidth);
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
                child: CustomScrollView(
                  key: PageStorageKey(widget.storageKey),
                  controller: _scroll,
                  slivers: [
                    SliverToBoxAdapter(
                      child: SizedBox(height: metrics.groupListTopGap),
                    ),
                    if (count > 0)
                      SliverPadding(
                        padding: sides,
                        sliver: DecoratedSliver(
                          decoration: style.surfaces.consoleGroupCard(
                            focused: false,
                          ),
                          sliver: SliverFixedExtentList.builder(
                            itemExtent: widget.extent,
                            itemCount: count,
                            itemBuilder: (context, index) => _LineHost(
                              fixedNav: widget.fixedNav,
                              row: widget.rows[index],
                              first: index == 0,
                              last: index == count - 1,
                              child: widget.line(index),
                            ),
                          ),
                        ),
                      )
                    else if (empty != null)
                      SliverPadding(
                        padding: sides,
                        sliver: SliverToBoxAdapter(child: empty),
                      ),
                    if (footer != null)
                      SliverPadding(
                        padding: sides,
                        sliver: SliverToBoxAdapter(
                          child: Padding(
                            padding: metrics.groupFooterPadding,
                            child: footer,
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(height: metrics.contentBottomPadding),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Subscribes only to whether this line holds the cursor.
class _LineHost extends ConsumerWidget {
  const _LineHost({
    required this.fixedNav,
    required this.row,
    required this.first,
    required this.last,
    required this.child,
  });

  final SettingsNavState? fixedNav;
  final int row;
  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = fixedNav;
    final focused = fixed != null
        ? fixed.rowIndex == row
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex == row));
    return Touchable(
      target: TouchItem(TouchArea.settingsRow, row),
      child: GroupedLine(
        focused: focused,
        first: first,
        last: last,
        child: child,
      ),
    );
  }
}

/// One line of a grouped card: a hairline under it unless it is the last, and
/// its ring drawn over the content, which it does not move.
class GroupedLine extends StatelessWidget {
  const GroupedLine({
    super.key,
    this.focused = false,
    required this.first,
    required this.last,
    required this.child,
  });

  final bool focused;
  final bool first;
  final bool last;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Stack(
      children: [
        Padding(
          padding: style.settings.groupRowPadding,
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

/// "← Applications / Moonlight", with a figure at the right end.
class SettingsBreadcrumb extends StatelessWidget {
  const SettingsBreadcrumb({
    super.key,
    required this.parent,
    required this.title,
    this.trailing,
  });

  final String parent;
  final String title;
  final String? trailing;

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
          Text('/', style: style.text.listCount),
          SizedBox(width: style.surfaces.consoleRowGap),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.breadcrumbCurrent,
            ),
          ),
          if (trailing case final trailing?)
            Text(trailing, style: style.text.listCount),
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

/// Texts joined by dots; the last one can be a figure or an accented note.
class DottedLine extends StatelessWidget {
  const DottedLine({super.key, required this.text, this.end, this.endStyle});

  final String text;
  final String? end;
  final TextStyle? endStyle;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Row(
      children: [
        Flexible(
          child: Text(
            text,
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
