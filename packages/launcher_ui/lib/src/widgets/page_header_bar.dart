import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:material_ui/material_ui.dart';

/// Top bar of the full-screen pages: icon and title.
class PageHeaderBar extends StatelessWidget {
  const PageHeaderBar({super.key, required this.icon, required this.title});

  final IconData icon;

  /// Already translated.
  final String title;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    return Container(
      height: settings.headerHeight,
      padding: settings.headerPadding,
      margin: settings.barMargin,
      decoration: style.surfaces.headerBar,
      child: Row(
        children: [
          Icon(
            icon,
            color: style.colors.onSurface,
            size: settings.headerIconSize,
          ),
          SizedBox(width: settings.headerGap),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.screenTitle,
            ),
          ),
        ],
      ),
    );
  }
}
