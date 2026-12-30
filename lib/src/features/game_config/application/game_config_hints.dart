// Button hints of the game configuration, as values: the full-screen footer
// and the one of Settings draw the same ones.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_nav_provider.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_values.dart';
import 'package:switch_launcher/src/features/game_config/models/game_config_schema.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/enhancement_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';

final gameConfigHintsProvider =
    Provider.autoDispose<ValueList<({String button, String label})>>((ref) {
      final strings = ref.watch(stringsProvider);
      final values = ref.watch(gameConfigValuesProvider);
      final area = ref.watch(gameConfigNavProvider.select((n) => n.area));
      final item = ref.watch(gameConfigFocusedItemProvider);
      final missing = ref.watch(missingEnhancementsProvider);
      final row = item == null ? null : values.rowOf(item);
      final resets =
          item is GameConfigResetAllItem || item is GameConfigOverrideItem;
      return ValueList([
        if (values.hasOverrides)
          (button: 'X', label: strings.text('Restore all')),
        if (item != null && gameConfigItemHelp(item, missing) != null)
          (button: '+', label: strings.text('Help')),
        if (row != null && row.pinnable)
          (button: 'Y', label: strings.text(row.pinned ? 'Unpin' : 'Pin'))
        else if (row != null && row.overridden && !resets)
          (button: 'Y', label: strings.text('Restore')),
        if (area == GameConfigArea.scope) ...[
          (
            button: ControllerButtonGlyph.leftRight,
            label: strings.text('Choose the profile'),
          ),
          (button: 'A', label: strings.text('Select')),
        ] else if (item == null)
          (button: 'A', label: strings.text('Select'))
        else if (item is GameConfigEnhancementStatusItem ||
            (item is GameConfigEnhancementItem &&
                item.option.isMissing(missing)))
          (button: 'A', label: strings.text('Help'))
        else if (row!.enabled)
          (
            button: item.isSlider ? ControllerButtonGlyph.leftRight : 'A',
            label: strings.text(resets ? 'Restore' : 'Adjust'),
          ),
        (button: 'B', label: strings.text('Back')),
      ]);
    });
