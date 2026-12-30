// Settings › Library › Game folders: "Add a folder…", then the configured
// folders and their game counts.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/settings/application/library_summary_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Library › Game folders: "Add a folder…", then the folders.
class GameFoldersList extends ConsumerWidget {
  const GameFoldersList({
    super.key,
    this.fixedNav,
    this.fixedSummary,
    required this.folders,
  });

  final SettingsNavState? fixedNav;
  final LibrarySummary? fixedSummary;
  final List<String> folders;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final style = context.style;
    final fixed = fixedNav;
    final LibrarySummary summary =
        fixedSummary ??
        (fixed != null
            ? const LibrarySummary()
            : ref.watch(librarySummaryProvider));
    final addFocused = fixed != null
        ? fixed.rowIndex == 0
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex == 0));
    return GroupedListPage(
      fixedNav: fixed,
      storageKey: 'settings-game-folders',
      rows: [for (var i = 1; i <= folders.length; i++) i],
      extent: style.settings.folderRowExtent,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SettingsCategoryHeading(SettingsCategoryId.library),
          SettingsBreadcrumb(
            parent: strings.text('Library'),
            title: strings.text('Game folders'),
            trailing: strings.folderCount(folders.length),
          ),
          SizedBox(height: style.surfaces.consoleSectionGap),
          Touchable(
            target: const TouchItem(TouchArea.settingsRow, 0),
            child: ConsoleActionRow(
              icon: LucideIcons.folderPlus,
              label: strings.text('Add a folder…'),
              description: strings.text(
                'Automatically scans Linux executables, AppImages and .exe files',
              ),
              focused: addFocused,
            ),
          ),
          SizedBox(height: style.settings.rowBottomMargin),
        ],
      ),
      empty: EmptyState(
        icon: LucideIcons.folderOpen,
        title: strings.text('No folders'),
        message: strings.text(
          'Every game found in these folders gets a tile on the home '
          'screen.',
        ),
      ),
      line: (index, {required focused}) => GameFolderLine(
        folder: folders[index],
        games: summary.folderGames[folders[index]],
      ),
    );
  }
}

/// A game folder: its path, where it lies, how many games it holds.
class GameFolderLine extends StatelessWidget {
  const GameFolderLine({super.key, required this.folder, this.games});

  final String folder;

  /// Null while the scan runs.
  final int? games;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    final strings = context.launcher.strings;
    return Row(
      children: [
        Container(
          width: settings.folderBadgeSize,
          height: settings.folderBadgeSize,
          decoration: style.surfaces.consoleHeadingBadge,
          child: Icon(
            LucideIcons.folderOpen,
            size: style.surfaces.consoleIconSize,
            color: style.colors.accent,
          ),
        ),
        SizedBox(width: settings.coverGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                folder,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.folderPath,
              ),
              DottedLine.cut(
                text: strings.text(FolderStorage.of(folder).label),
                end: games == null ? null : strings.gameCount(games!),
              ),
            ],
          ),
        ),
        SizedBox(width: settings.coverGap),
        LineButton(
          icon: LucideIcons.trash2,
          target: TouchItem(TouchArea.settingsRow, RemoveFolderTouch(folder)),
        ),
      ],
    );
  }
}
