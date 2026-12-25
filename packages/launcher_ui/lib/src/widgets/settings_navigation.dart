// The sidebar item and the headings of a settings page.

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/touch/touch_input.dart';
import 'package:launcher_ui/src/widgets/focus_frame.dart';
import 'package:material_ui/material_ui.dart';

/// Non-selectable zone heading in the sidebar, shown in capitals.
class SidebarSectionHeading extends StatelessWidget {
  const SidebarSectionHeading({
    super.key,
    required this.label,
    this.first = false,
  });

  final String label;

  /// When false, a subtle horizontal separator precedes the label.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!first)
          Container(
            height: settings.hairline,
            margin: settings.sidebarSectionRuleMargin,
            color: style.colors.dividerSoft,
          ),
        Padding(
          padding: settings.sidebarSectionPadding(first: first),
          child: Text(
            label.toUpperCase(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.text.sidebarSectionLabel,
          ),
        ),
      ],
    );
  }
}

/// One category of the sidebar.
class SidebarItem extends StatelessWidget {
  const SidebarItem({
    super.key,
    required this.title,
    required this.icon,
    required this.isCurrent,
    this.dimmed = false,
    this.hasBadge = false,
  });
  final String title;
  final IconData icon;

  /// The open category.
  final bool isCurrent;

  /// The cursor is elsewhere: the current item keeps its marker, not the focus.
  final bool dimmed;

  /// Shows a subtle accent indicator dot on the right of the category row.
  final bool hasBadge;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    final colors = style.colors;
    final focused = isCurrent && !dimmed;
    return Padding(
      padding: settings.sidebarItemMargin,
      child: FocusFrame(
        active: focused,
        radius: style.radii.row,
        child: AnimatedContainer(
          duration: context.motion.fast,
          height: settings.sidebarItemHeight,
          padding: settings.sidebarItemPadding,
          decoration: style.surfaces.listRow(focused: focused),
          child: Row(
            children: [
              // Console marker for the open category.
              AnimatedContainer(
                duration: context.motion.fast,
                width: settings.currentMarkerWidth,
                height: settings.currentMarkerHeight,
                decoration: settings.currentMarker(current: isCurrent),
              ),
              SizedBox(width: settings.sidebarMarkerGap),
              Icon(
                icon,
                size: settings.sidebarIconSize,
                color: isCurrent ? colors.accent : colors.muted,
              ),
              SizedBox(width: settings.sidebarGap),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.listItem.copyWith(
                    color: isCurrent ? colors.accent : colors.onSurface,
                  ),
                ),
              ),
              if (hasBadge) ...[
                SizedBox(width: settings.rowActionGap),
                DecoratedBox(
                  decoration: settings.sidebarBadge,
                  child: SizedBox.square(dimension: settings.sidebarBadgeSize),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Title of the open category or sub-menu, at the top of its rows.
class CategoryHeading extends StatelessWidget {
  const CategoryHeading({
    super.key,
    required this.icon,
    required this.title,
    this.parent,
  });
  final IconData icon;
  final String title;

  /// Optional parent category title shown as a breadcrumb (`‹ Parent › Title`).
  /// Touching the parent acts as **B**.
  final String? parent;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    final parent = this.parent;
    return Padding(
      padding: EdgeInsets.only(bottom: settings.headingBottomPadding),
      child: Row(
        children: [
          if (parent != null) ...[
            Touchable(
              target: const TouchKey(NavKey.b),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.chevron_left_rounded,
                    size: settings.headingIconSize,
                    color: style.colors.accent,
                  ),
                  Text(parent, style: style.text.categoryTitleMuted),
                ],
              ),
            ),
            SizedBox(width: settings.breadcrumbSeparatorGap),
            Icon(
              Icons.chevron_right_rounded,
              size: settings.headingIconSize,
              color: style.colors.muted,
            ),
            SizedBox(width: settings.breadcrumbSeparatorGap),
          ] else ...[
            Icon(
              icon,
              color: style.colors.accent,
              size: settings.headingIconSize,
            ),
            SizedBox(width: settings.headingGap),
          ],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.categoryTitle,
            ),
          ),
        ],
      ),
    );
  }
}

/// Heading of a group of rows, shown in capitals.
class SectionHeading extends StatelessWidget {
  const SectionHeading({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Padding(
      padding: style.settings.sectionHeadingPadding,
      child: Text(label.toUpperCase(), style: style.text.sectionLabel),
    );
  }
}
