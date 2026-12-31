// Layer 5 — Settings page (§5.5, §7), Nintendo Switch-inspired layout.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/health_page.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/log_viewer_page.dart';
import 'package:switch_launcher/src/features/game_config/application/game_config_hints.dart';
import 'package:switch_launcher/src/features/game_config/presentation/game_config_view.dart';
import 'package:switch_launcher/src/features/games/application/file_panel_provider.dart';
import 'package:switch_launcher/src/features/games/presentation/file_panel_view.dart';
import 'package:switch_launcher/src/features/profile/presentation/activity_stats_page.dart';
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/application_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/artwork_sub_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/catalog_application_page.dart';
import 'package:switch_launcher/src/features/settings/presentation/connection_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_content_pane.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sidebar.dart';
import 'package:switch_launcher/src/features/settings/presentation/wifi_network_page.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

export 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key, this.preview});

  /// Null: each region subscribes to what it shows, and the page itself to
  /// nothing.
  final SettingsPreview? preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LauncherStyleScope.settings(
      child: Builder(
        builder: (context) {
          final style = context.style;
          return ColoredBox(
            color: style.colors.background,
            child: SafeArea(
              child: Column(
                children: [
                  SettingsTopBar(
                    title: context.launcher.strings.text('System Settings'),
                    fixedStatus: preview?.status,
                  ),
                  Expanded(
                    // Stretched: the content pane fills the height and its
                    // rows start at the top, however few they are.
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: style.settings.sidebarWidth,
                          child: SettingsSidebar(
                            fixedNav: preview?.nav,
                            fixedStructure: preview?.view.structure,
                          ),
                        ),
                        Container(
                          width: style.settings.hairline,
                          color: style.colors.divider,
                        ),
                        Expanded(
                          child: ColoredBox(
                            color: style.settings.detailPane,
                            child: _SettingsContentHost(preview: preview),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _SettingsHintHost(preview: preview),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _SettingsContentHost extends ConsumerWidget {
  const _SettingsContentHost({required this.preview});

  final SettingsPreview? preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = this.preview;
    final fixed = preview?.nav;
    final (category, learning, subPage) = fixed != null
        ? (fixed.categoryIndex, fixed.activity is LearningButton, fixed.subPage)
        : ref.watch(
            settingsNavProvider.select(
              (n) => (n.categoryIndex, n.activity is LearningButton, n.subPage),
            ),
          );
    final panel = preview == null
        ? ref.watch(filePanelProvider)
        : preview.browser;
    final Settings settings = preview?.settings ?? ref.watch(settingsProvider);
    // The readings (machine, address, games found) belong to their rows.
    final SettingsStructure structure =
        preview?.view.structure ??
        ref.watch(settingsViewProvider.select((v) => v.structure));
    final entry = switch (subPage) {
      ApplicationSubPage(:final id) =>
        structure.applications.where((e) => e.id == id).firstOrNull,
      _ => null,
    };
    final detectedApp = switch (subPage) {
      CatalogApplicationSubPage(:final catalogId) =>
        ref
            .watch(detectedApplicationsProvider)
            .where((a) => a.id == catalogId)
            .firstOrNull,
      _ => null,
    };
    return Stack(
      fit: StackFit.expand,
      children: [
        // A category comes in from its side of the sidebar, a sub-page from
        // the right, and the page it was opened from back from the left.
        ContentSwitcher(
          value: category,
          child: ContentSwitcher(
            value: switch (subPage) {
              null => 0,
              WifiNetworkSubPage() || ArtworkSubPage() => 2,
              _ => 1,
            },
            axis: Axis.horizontal,
            child: switch (subPage) {
              // Gone from the configuration: the navigation is on its way back.
              ApplicationSubPage() when entry == null =>
                const SizedBox.shrink(),
              ApplicationSubPage() => ApplicationPage(
                key: ValueKey(entry!.id),
                fixedNav: fixed,
                fixedPlayTimes: preview?.playTimes,
                entry: entry,
                settings: settings,
              ),
              CatalogApplicationSubPage() when detectedApp == null =>
                const SizedBox.shrink(),
              CatalogApplicationSubPage() => CatalogApplicationPage(
                key: ValueKey(detectedApp!.id),
                application: detectedApp,
                settings: settings,
              ),
              ArtworkSubPage(:final target, :final canBrowseLocal) =>
                ArtworkSubPageView(
                  key: ValueKey(target.catalogId),
                  target: target,
                  canBrowseLocal: canBrowseLocal,
                  settings: settings,
                  fixedNav: fixed,
                ),
              AddApplicationSubPage() => AddApplicationList(
                fixedNav: fixed,
                fixedInstalled: preview?.installed,
              ),
              GameFoldersSubPage() => GameFoldersList(
                fixedNav: fixed,
                fixedSummary: preview?.library,
                folders: settings.sources.gameFolders,
              ),
              ConnectionsSubPage(:final list) => ConnectionsList(
                fixedNav: fixed,
                fixedEntries: preview?.connections,
                list: list,
              ),
              WifiNetworkSubPage(:final ssid) => WifiNetworkPage(
                fixedNav: fixed,
                fixedPage: preview?.wifiPage,
                ssid: ssid,
              ),
              GameConfigSubPage() => _GameConfigPane(
                category: kSettingsSchema.firstWhere((c) => c.embedsGameConfig),
                fixedNav: fixed,
              ),
              ActivityStatsSubPage() => ActivityStatsPage(
                parentTitle: context.launcher.strings.text(
                  kSettingsSchema[category].title,
                ),
                selectedIndex:
                    fixed?.rowIndex ??
                    ref.watch(settingsNavProvider.select((n) => n.rowIndex)),
                fixedStats: preview?.view.activityStats,
              ),
              LogViewerSubPage() => LogViewerPage(
                parentTitle: context.launcher.strings.text(
                  kSettingsSchema[category].title,
                ),
              ),
              HealthSubPage() => HealthPage(
                fixedItems: preview?.health,
                parentTitle: context.launcher.strings.text(
                  kSettingsSchema[category].title,
                ),
                selectedIndex:
                    fixed?.rowIndex ??
                    ref.watch(settingsNavProvider.select((n) => n.rowIndex)),
              ),
              SubMenuSubPage(:final returnRow) => SettingsContentPane(
                preview: preview,
                categoryIndex: category,
                parentRowIndex: returnRow,
                structure: structure,
                settings: settings,
              ),
              null when kSettingsSchema[category].embedsGameConfig =>
                _GameConfigPane(
                  category: kSettingsSchema[category],
                  fixedNav: fixed,
                ),
              null when kSettingsSchema[category].listsApplications =>
                ApplicationsList(
                  fixedNav: fixed,
                  category: kSettingsSchema[category],
                  applications: structure.applications,
                  home: settings.home,
                  fixedPlayTimes: preview?.playTimes,
                ),
              null => SettingsContentPane(
                preview: preview,
                categoryIndex: category,
                structure: structure,
                settings: settings,
              ),
            },
          ),
        ),
        if (learning) const _LearningOverlay(),
        if (panel != null) FilePanelView(panel: panel),
      ],
    );
  }
}

class _GameConfigPane extends ConsumerWidget {
  const _GameConfigPane({required this.category, required this.fixedNav});

  final CatDef category;

  /// Navigation frozen for previews; null follows [settingsNavProvider].
  final SettingsNavState? fixedNav;

  @override
  Widget build(BuildContext context, WidgetRef ref) => GameConfigEmbeddedView(
    active:
        fixedNav?.onContent ??
        ref.watch(settingsNavProvider.select((n) => n.onContent)),
    heading: SettingsCategoryHeading(category.id),
  );
}

class _SettingsHintHost extends ConsumerWidget {
  const _SettingsHintHost({required this.preview});

  final SettingsPreview? preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readOnly = switch (preview) {
      final preview? => _isReadOnlySubPage(preview.nav),
      null => ref.watch(settingsNavProvider.select(_isReadOnlySubPage)),
    };
    return SettingsFooterBar(
      note: readOnly
          ? null
          : 'Changes apply live to the home screen and the quick menu',
      hints: switch (preview) {
        SettingsPreview(browser: _?) => ValueList(const []),
        final preview? when !onGameConfig(preview.nav) => settingsHints(
          preview.nav,
          preview.view.structure,
          preview.settings,
          context.launcher.strings,
          connection: switch (preview.nav.row?.slot) {
            final slot? => ConnectionsHub.of(
              preview.view.wifi,
              preview.view.bluetooth,
            )[slot],
            null => preview.connections?.elementAtOrNull(
              preview.nav.rowIndex ?? 0,
            ),
          },
          wifiPage: preview.wifiPage,
          installed: preview.installed?.elementAtOrNull(
            preview.nav.rowIndex ?? 0,
          ),
          unavailable: preview.nav.row?.unavailable?.call(preview.view) != null,
        ),
        null => ref.watch(settingsHintsProvider),
        // Its cursor lives in its own providers, even in a preview.
        _ => ref.watch(gameConfigHintsProvider),
      },
    );
  }
}

bool _isReadOnlySubPage(SettingsNavState nav) => switch (nav.subPage) {
  ActivityStatsSubPage() ||
  HealthSubPage() ||
  LogViewerSubPage() ||
  WifiNetworkSubPage() => true,
  SubMenuSubPage(:final returnRow) =>
    nav.category.rows.elementAtOrNull(returnRow)?.browsableSubPage ?? false,
  _ => false,
};

class _LearningOverlay extends StatelessWidget {
  const _LearningOverlay();

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    final strings = context.launcher.strings;
    return ColoredBox(
      color: style.colors.scrimLearning,
      child: Center(
        child: Container(
          width: settings.learningWidth,
          padding: settings.learningCardPadding,
          decoration: style.surfaces.panel,
          foregroundDecoration: style.surfaces.panelOutline,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.gamepad2,
                color: style.colors.accent,
                size: settings.learningIconSize,
              ),
              SizedBox(height: settings.learningTitleGap),
              Text(
                strings.text('Press a button or combo'),
                textAlign: TextAlign.center,
                style: style.text.dialogTitle,
              ),
              SizedBox(height: settings.learningBodyGap),
              Text(
                strings.text('The next gesture will become your Guide button.'),
                textAlign: TextAlign.center,
                style: style.text.bodyMuted,
              ),
              SizedBox(height: settings.learningHintGap),
              ControllerHint(button: 'B', label: strings.text('Cancel')),
            ],
          ),
        ),
      ),
    );
  }
}
