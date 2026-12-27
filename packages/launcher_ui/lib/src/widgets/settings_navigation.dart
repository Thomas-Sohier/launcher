// The sidebar of the settings pages: its items and group labels.

import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/widgets/focus_frame.dart';
import 'package:material_ui/material_ui.dart';

/// Label of a group of categories in the sidebar.
class SidebarSectionHeading extends StatelessWidget {
  const SidebarSectionHeading({
    super.key,
    required this.label,
    this.first = false,
  });

  final String label;

  /// At the top of the sidebar: no gap above.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return Padding(
      padding: style.settings.sidebarSectionPadding(first: first),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: style.text.sidebarSectionLabel,
      ),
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
    this.count,
  });
  final String title;
  final IconData icon;

  /// The open category.
  final bool isCurrent;

  /// The cursor is elsewhere: the current item keeps its marker, not the focus.
  final bool dimmed;

  /// Shows a subtle accent indicator dot on the right of the category row.
  final bool hasBadge;

  /// Figure on the right of the row; null for none.
  final String? count;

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
        outline: false,
        child: AnimatedContainer(
          duration: context.motion.fast,
          height: settings.sidebarItemHeight,
          padding: settings.sidebarItemPadding,
          decoration: isCurrent
              ? style.surfaces.consoleCardActive(focused: focused)
              : null,
          child: Row(
            children: [
              Icon(
                icon,
                size: settings.sidebarIconSize,
                color: isCurrent ? colors.accent : colors.rowChevron,
              ),
              SizedBox(width: settings.sidebarGap),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.sidebarItem.copyWith(
                    color: isCurrent ? colors.onSurface : colors.sidebarText,
                  ),
                ),
              ),
              if (count case final count?) ...[
                SizedBox(width: settings.sidebarGap),
                Text(count, style: style.text.consoleValueSmall),
              ],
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
