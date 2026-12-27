import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/enhancements/models/enhancement.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';

/// The rows of every category of a scope, as the page draws them.
List<GameConfigItem> allGameConfigItems({
  required bool includeResetAll,
  EnhancementGaps missing = const {},
  CatalogSourceKind? gameSource,
  ApplicationLaunchSpec? gameLaunchSpec,
}) => [
  for (final category in buildGameConfigCategories(
    includeResetAll: includeResetAll,
    includeControllerProfile: false,
  ))
    ...buildGameConfigCategoryItems(
      category,
      includeResetAll: includeResetAll,
      missing: missing,
      gameSource: gameSource,
      gameLaunchSpec: gameLaunchSpec,
    ),
];
