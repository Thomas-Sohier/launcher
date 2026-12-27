// What a list says while it has nothing to show.

import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:material_ui/material_ui.dart';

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
