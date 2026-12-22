import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:material_ui/material_ui.dart';

/// Full-width horizontal rule between the header, the list and the footer of
/// a panel.
class Rule extends StatelessWidget {
  const Rule({super.key});

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return ColoredBox(
      color: style.colors.divider,
      child: SizedBox(height: style.surfaces.rule, width: double.infinity),
    );
  }
}
