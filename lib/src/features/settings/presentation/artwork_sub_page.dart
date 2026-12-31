// Sub-page for managing an application's artwork: Cover (vertical/tile) and
// Background image (widescreen hero).

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/artwork_search/models/artwork_search_state.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_row_tile.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class ArtworkSubPageView extends ConsumerWidget {
  const ArtworkSubPageView({
    super.key,
    required this.target,
    required this.canBrowseLocal,
    required this.settings,
    this.fixedNav,
  });

  final ArtworkSearchTarget target;
  final bool canBrowseLocal;
  final Settings settings;
  final SettingsNavState? fixedNav;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style;
    final surfaces = style.surfaces;
    final settingsStyle = style.settings;
    final strings = context.launcher.strings;

    final focusedRow = fixedNav != null
        ? (fixedNav!.onContent ? fixedNav!.rowIndex : null)
        : ref.watch(
            settingsNavProvider.select((n) => n.onContent ? n.rowIndex : null),
          );

    final hasCustomCover = target.manualEntryId != null
        ? ref.watch(
            configProvider.select(
              (c) => c.value?.entryById(target.manualEntryId!)?.icon != null,
            ),
          )
        : settings.sources.customArtworks.containsKey(target.catalogId);

    final metadata = ref.watch(
      gameMetadataProvider.select((m) => m.value?[target.catalogId]),
    );
    final hasHero = (metadata?.heroPath ?? '').isNotEmpty;
    final idLabel = metadata?.steamAppId != null
        ? 'Steam #${metadata!.steamAppId}'
        : metadata?.steamGridDbId != null
        ? 'SGDB #${metadata!.steamGridDbId}'
        : strings.text('None');

    return SingleChildScrollView(
      padding: settingsStyle.contentPadding,
      child: SettingsColumn(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SettingsCategoryHeading(SettingsCategoryId.applications),
            SettingsBreadcrumb(
              parent: target.title,
              title: strings.text('Artwork'),
            ),
            SizedBox(height: surfaces.consoleSectionGap),
            Touchable(
              target: const TouchItem(
                TouchArea.settingsRow,
                SettingsRowTouch(0, NavKey.a),
              ),
              child: RowControl(
                icon: LucideIcons.image,
                label: strings.text('Cover'),
                trailingText: strings.text(
                  hasCustomCover ? 'Custom' : 'Default',
                ),
                focused: focusedRow == 0,
              ),
            ),
            SizedBox(height: surfaces.consoleRowGap),
            Touchable(
              target: const TouchItem(
                TouchArea.settingsRow,
                SettingsRowTouch(1, NavKey.a),
              ),
              child: RowControl(
                icon: LucideIcons.monitor,
                label: strings.text('Background image'),
                trailingText: strings.text(hasHero ? 'Custom' : 'None'),
                focused: focusedRow == 1,
              ),
            ),
            SizedBox(height: surfaces.consoleRowGap),
            Touchable(
              target: const TouchItem(
                TouchArea.settingsRow,
                SettingsRowTouch(2, NavKey.a),
              ),
              child: RowControl(
                icon: LucideIcons.keyRound,
                label: strings.text('Game ID'),
                description: strings.text('Title, Steam ID or sgdb:ID'),
                trailingText: idLabel,
                focused: focusedRow == 2,
              ),
            ),
            if (canBrowseLocal && target.manualEntryId != null) ...[
              SizedBox(height: surfaces.consoleRowGap),
              Touchable(
                target: const TouchItem(
                  TouchArea.settingsRow,
                  SettingsRowTouch(3, NavKey.a),
                ),
                child: RowControl(
                  icon: LucideIcons.folderOpen,
                  label: strings.text('Choose a local image…'),
                  focused: focusedRow == 3,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
