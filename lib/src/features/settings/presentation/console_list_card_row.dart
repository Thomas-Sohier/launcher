// Rounded console card row shared by list pages (Connections, Applications,
// Library folders).

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Rounded console card row for Applications, Library folders and Connections.
class ConsoleListCardRow extends StatelessWidget {
  const ConsoleListCardRow({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.badgeText,
    this.trailing,
    this.selected = false,
    this.active = false,
    this.navigates = false,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final String? badgeText;
  final Widget? trailing;
  final bool selected;
  final bool active;
  final bool navigates;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    return Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
      child: ConsoleCard(
        focused: selected,
        active: active,
        child: Row(
          children: [
            leading,
            SizedBox(width: surfaces.consoleLeadingGap),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.consoleRowLabel,
                        ),
                      ),
                      if (badgeText != null) ...[
                        SizedBox(width: surfaces.consoleInlineGap),
                        Text(
                          badgeText!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.consoleTileStatus.copyWith(
                            color: active ? colors.accent : colors.textSubtle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleRowDescription,
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              SizedBox(width: surfaces.consoleInlineGap),
              trailing!,
            ],
            if (navigates) ...[
              SizedBox(width: surfaces.consoleSmallGap),
              Icon(
                LucideIcons.chevronRight,
                size: surfaces.consoleChevronSize,
                color: selected ? colors.onSurface : colors.muted,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
