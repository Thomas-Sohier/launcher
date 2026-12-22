import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';

/// Top bar of the full-screen pages: icon and translated title.
class PageHeaderBar extends StatelessWidget {
  const PageHeaderBar({super.key, required this.icon, required this.title});

  final IconData icon;

  /// English key, translated here.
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
          Text(
            context.launcher.strings.text(title),
            style: style.text.screenTitle,
          ),
        ],
      ),
    );
  }
}
