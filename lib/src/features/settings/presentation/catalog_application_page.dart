// Sub-page for an auto-detected catalogue application (Steam, Flatpak,
// emulation, local game folder): online cover search, provider ID mapping,
// favourite/hidden toggles, and performance profile.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/presentation/application_meta.dart'
    as catalog_meta;
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_row_tile.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/shared/navigation/focus_scroll_tracker.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class CatalogApplicationPage extends ConsumerStatefulWidget {
  const CatalogApplicationPage({
    super.key,
    required this.application,
    required this.settings,
  });

  final CatalogApplication application;
  final Settings settings;

  @override
  ConsumerState<CatalogApplicationPage> createState() =>
      _CatalogApplicationPageState();
}

class _CatalogApplicationPageState
    extends ConsumerState<CatalogApplicationPage> {
  final FocusScrollTracker _scroll = FocusScrollTracker();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(false));
    ref.listenManual(
      settingsNavProvider.select((n) => n.rowIndex),
      (_, _) =>
          WidgetsBinding.instance.addPostFrameCallback((_) => _follow(true)),
    );
  }

  @override
  void didUpdateWidget(covariant CatalogApplicationPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.application.id != oldWidget.application.id) {
      _scroll.resetKeys();
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(false));
    }
  }

  void _follow(bool animate) {
    if (!mounted) return;
    final nav = ref.read(settingsNavProvider);
    if (nav.subPage == null) return;
    _scroll.scrollTo(
      nav.rowIndex,
      context: context,
      animate: animate,
      alignment: .5,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final settingsStyle = style.settings;
    final strings = context.launcher.strings;
    final app = widget.application;
    final settings = widget.settings;
    final played = ref.watch(
      playTimeProvider.select((t) => (t.value ?? const {})[app.id]),
    );
    final metadata = ref.watch(
      gameMetadataProvider.select((m) => m.value?[app.id]),
    );
    final focusedRow = ref.watch(
      settingsNavProvider.select((n) => n.onContent ? n.rowIndex : null),
    );
    final hasCustomCover = settings.sources.customArtworks.containsKey(app.id);
    final isHidden = settings.home.hiddenEntryIds.contains(app.id);
    final isFavorite = settings.home.favoriteEntries.contains(app.id);
    final sectionGap = SizedBox(height: surfaces.consoleSectionGap);

    return LauncherScrollbar(
      controller: _scroll.controller,
      child: SingleChildScrollView(
        controller: _scroll.controller,
        padding: settingsStyle.contentPadding,
        child: SettingsColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SettingsCategoryHeading(SettingsCategoryId.applications),
              SettingsBreadcrumb(
                parent: strings.text('Applications'),
                title: app.title,
                trailing: played == null ? null : strings.playedFor(played),
              ),
              sectionGap,
              DecoratedBox(
                decoration: surfaces.consoleGroupCard(focused: false),
                child: Padding(
                  padding: settingsStyle.profileCardPadding,
                  child: Row(
                    children: [
                      OutlinedCover(
                        title: app.title,
                        artwork: app.artwork,
                        large: true,
                      ),
                      SizedBox(width: surfaces.consoleSectionGap),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ApplicationTitle(title: app.title, large: true),
                            SizedBox(height: settingsStyle.headerLineGap),
                            Text(
                              catalog_meta.applicationSource(
                                app,
                                strings,
                                metadata: metadata,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: style.text.consoleScreenSubtitle,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              sectionGap,
              ConsoleSectionLabel(strings.text('Presentation')),
              SizedBox(height: surfaces.consoleRowGap),
              KeyedSubtree(
                key: _scroll.keyFor(CatalogAppField.launch.index),
                child: Touchable(
                  target: TouchItem(
                    TouchArea.settingsRow,
                    SettingsRowTouch(CatalogAppField.launch.index, NavKey.a),
                  ),
                  child: RowControl(
                    icon: LucideIcons.play,
                    label: strings.text('Launch'),
                    description: strings.text(
                      'Start the application now (even if hidden from home)',
                    ),
                    focused: focusedRow == CatalogAppField.launch.index,
                  ),
                ),
              ),
              SizedBox(height: surfaces.consoleRowGap),
              KeyedSubtree(
                key: _scroll.keyFor(CatalogAppField.cover.index),
                child: RowControl(
                  icon: LucideIcons.info,
                  label: strings.text('Game info'),
                  description: hasCustomCover
                      ? strings.text(
                          'Custom cover active · search online, replace or reset',
                        )
                      : strings.text(
                          'Search online (Steam / SteamGridDB) by title or ID',
                        ),
                  trailingText: metadata?.steamAppId != null
                      ? 'Steam #${metadata!.steamAppId}'
                      : metadata?.steamGridDbId != null
                      ? 'SGDB #${metadata!.steamGridDbId}'
                      : null,
                  focused: focusedRow == CatalogAppField.cover.index,
                ),
              ),
              SizedBox(height: surfaces.consoleRowGap),
              KeyedSubtree(
                key: _scroll.keyFor(CatalogAppField.favorite.index),
                child: RowControl(
                  label: strings.text('Pin as a favourite on the home screen'),
                  description: strings.text(
                    'Shows the application in the favourites row',
                  ),
                  on: isFavorite,
                  focused: focusedRow == CatalogAppField.favorite.index,
                  disabledReason: isHidden
                      ? strings.text('Hidden from the home screen')
                      : null,
                ),
              ),
              SizedBox(height: surfaces.consoleRowGap),
              KeyedSubtree(
                key: _scroll.keyFor(CatalogAppField.hidden.index),
                child: RowControl(
                  label: strings.text('Hide from the home screen'),
                  description: strings.text(
                    'Keeps the application here, without its tile',
                  ),
                  on: isHidden,
                  focused: focusedRow == CatalogAppField.hidden.index,
                ),
              ),
              sectionGap,
              ConsoleSectionLabel(strings.text('Profile and management')),
              SizedBox(height: surfaces.consoleRowGap),
              KeyedSubtree(
                key: _scroll.keyFor(CatalogAppField.performance.index),
                child: RowControl(
                  icon: LucideIcons.gauge,
                  label: strings.performanceProfileOf(app.title),
                  description: strings.text(
                    'TDP, frame rate limit, OptiScaler, MAKO and controller for this title',
                  ),
                  focused: focusedRow == CatalogAppField.performance.index,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
