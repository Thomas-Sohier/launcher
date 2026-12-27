// The pieces of the Settings pages that list things (applications, game
// folders) and of the sub-page of one of them: a row led by a thumbnail, a
// breadcrumb, a header card and an empty state. Texts arrive translated, the
// thumbnails already built.

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/src/theme/launcher_motion.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/theme/lucide_icons.dart';
import 'package:launcher_ui/src/touch/touch_input.dart';
import 'package:launcher_ui/src/widgets/focus_frame.dart';
import 'package:material_ui/material_ui.dart';

/// A comfortable row of a list: thumbnail, title over a quiet line, and a
/// chevron when it opens a page.
class LibraryRow extends StatelessWidget {
  const LibraryRow({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    required this.selected,
    this.showRule = true,
    this.navigates = false,
    this.trailing,
  });

  /// Square thumbnail, at [SettingsStyle.thumbnailSize].
  final Widget leading;
  final String title;
  final String? subtitle;
  final bool selected;
  final bool showRule;
  final bool navigates;

  /// The value at the end of the row, such as a [ToggleSwitch].
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    return Container(
      decoration: showRule ? style.surfaces.rowRule : null,
      padding: metrics.rowMargin,
      child: FocusFrame(
        active: selected,
        radius: style.radii.row,
        child: AnimatedContainer(
          duration: context.motion.fast,
          height: metrics.libraryRowHeight,
          padding: metrics.libraryRowPadding,
          decoration: style.surfaces.listRow(focused: selected),
          child: Row(
            children: [
              SizedBox.square(dimension: metrics.thumbnailSize, child: leading),
              SizedBox(width: metrics.libraryRowGap),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.listItem,
                    ),
                    if (subtitle case final subtitle?)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.bodyMuted,
                      ),
                  ],
                ),
              ),
              ?trailing,
              if (navigates)
                Icon(
                  LucideIcons.chevronRight,
                  size: metrics.navigateChevronSize,
                  color: style.colors.muted,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An icon in place of a cover ("Add…", a folder).
class LibraryIcon extends StatelessWidget {
  const LibraryIcon(this.icon, {super.key, this.accent = false});
  final IconData icon;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return DecoratedBox(
      decoration: style.settings.thumbnailBox,
      child: Icon(
        icon,
        size: style.settings.thumbnailIconSize,
        color: accent ? style.colors.accent : style.colors.muted,
      ),
    );
  }
}

/// `‹ Parent › Current` above a sub-page. Touching it is **B**.
class PageBreadcrumb extends StatelessWidget {
  const PageBreadcrumb({
    super.key,
    required this.parent,
    required this.current,
  });
  final String parent;
  final String current;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    return Padding(
      padding: metrics.breadcrumbPadding,
      child: Row(
        children: [
          Touchable(
            target: const TouchKey(NavKey.b),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  LucideIcons.chevronLeft,
                  size: metrics.headingIconSize,
                  color: style.colors.accent,
                ),
                Text(parent, style: style.text.categoryTitleMuted),
              ],
            ),
          ),
          SizedBox(width: metrics.breadcrumbSeparatorGap),
          Icon(
            LucideIcons.chevronRight,
            size: metrics.headingIconSize,
            color: style.colors.muted,
          ),
          SizedBox(width: metrics.breadcrumbSeparatorGap),
          Expanded(
            child: Text(
              current,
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

/// Large cover, name and command at the top of an application's page.
class SubPageHeader extends StatelessWidget {
  const SubPageHeader({
    super.key,
    required this.cover,
    required this.title,
    required this.detail,
  });

  /// Square, at [SettingsStyle.headerCoverSize].
  final Widget cover;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    return Padding(
      padding: metrics.subPageHeaderPadding,
      child: Row(
        children: [
          SizedBox.square(dimension: metrics.headerCoverSize, child: cover),
          SizedBox(width: metrics.subPageHeaderGap),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.screenTitle,
                ),
                Text(
                  detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.bodyMuted,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// What a list says while it has nothing to show.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });
  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    return Padding(
      padding: metrics.emptyStatePadding,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            icon,
            size: metrics.emptyStateIconSize,
            color: style.colors.muted,
          ),
          SizedBox(height: metrics.learningBodyGap),
          Text(title, textAlign: TextAlign.center, style: style.text.listItem),
          SizedBox(height: metrics.rowBottomMargin),
          Text(
            message,
            textAlign: TextAlign.center,
            style: style.text.bodyMuted,
          ),
        ],
      ),
    );
  }
}
