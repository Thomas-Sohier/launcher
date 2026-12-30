import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/launcher_scope_host.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_view.dart';
import 'package:switch_launcher/src/features/help/help_bubble.dart';

/// Route `/game-config`.
class GameConfigContainer extends StatelessWidget {
  const GameConfigContainer({super.key});

  @override
  Widget build(BuildContext context) => const LauncherRouteScaffold(
    body: Stack(
      fit: StackFit.expand,
      children: [GameConfigPage(), HelpBubble()],
    ),
  );
}
