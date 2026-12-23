import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_page.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class GameConfigContainer extends StatelessWidget {
  const GameConfigContainer({super.key});

  @override
  Widget build(BuildContext context) =>
      const LauncherRouteScaffold(body: GameConfigPage());
}
