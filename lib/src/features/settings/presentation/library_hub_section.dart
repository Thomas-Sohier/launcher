// Settings › Library: what the catalogue holds, the automatic sources, the game
// folders in one card, then how Windows games start and the scan.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/settings/application/library_summary_provider.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/library_pages.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

class LibraryHubSection extends ConsumerWidget {
  const LibraryHubSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = SettingsRowsScope.of(context);
    final preview = scope.preview;
    final strings = context.launcher.strings;
    final sources = scope.settings.sources;
    final summary = preview != null
        ? preview.library ?? const LibrarySummary()
        : ref.watch(librarySummaryProvider);
    final now = preview != null ? preview.status.now : ref.watch(clockProvider);

    Widget source(SettingsRowState row, CatalogSourceKind kind) =>
        ConsoleToggleRow(
          label: row.label,
          description:
              _found(kind, summary.sources[kind], strings) ?? row.description,
          checked: row.on ?? false,
          focused: row.focused,
        );

    return SettingsRows(
      before: {
        SettingsRowId.automaticSources: _CatalogueLine(
          summary: summary,
          sources: sources,
          now: now,
        ),
      },
      trailing: {
        SettingsRowId.localGameFolders: Text(
          strings.folderCount(sources.gameFolders.length),
          style: context.style.text.listCount,
        ),
      },
      builders: {
        SettingsRowId.steamLibrary: (_, row) =>
            source(row, CatalogSourceKind.steam),
        SettingsRowId.flatpakApplications: (_, row) =>
            source(row, CatalogSourceKind.flatpak),
        SettingsRowId.emulation: (_, row) =>
            source(row, CatalogSourceKind.emulation),
        SettingsRowId.desktopEntries: (_, row) =>
            source(row, CatalogSourceKind.desktop),
        SettingsRowId.gameFolders: (_, row) => _FoldersCard(
          folders: sources.gameFolders,
          games: summary.folderGames,
          focused: row.focused,
        ),
        SettingsRowId.refreshCatalogue: (_, row) => ConsoleActionRow(
          icon: row.def.icon,
          label: summary.scan is LibraryScanRunning
              ? strings.text('Scanning the sources…')
              : row.label,
          description: row.description,
          focused: row.focused,
        ),
      },
    );
  }
}

/// What a source gave; null when it is off or still scanning.
String? _found(
  CatalogSourceKind kind,
  List<String>? titles,
  AppStrings strings,
) {
  if (titles == null) return null;
  final count = titles.length;
  return switch (kind) {
    CatalogSourceKind.steam => [
      strings.steamGamesFound(count),
      if (count > 0) titles.join(', '),
    ].join(' · '),
    CatalogSourceKind.flatpak => [
      strings.flatpaksFound(count),
      if (count > 0) titles.join(', '),
    ].join(' · '),
    CatalogSourceKind.emulation =>
      '${strings.romsFound(count)} · '
          '${strings.text('Configured emulators and system folders')}',
    CatalogSourceKind.desktop => strings.desktopEntriesFound(count),
    _ => null,
  };
}

/// "71 items indexed · Steam, Flatpak, Emulation", and the last scan.
class _CatalogueLine extends StatelessWidget {
  const _CatalogueLine({
    required this.summary,
    required this.sources,
    required this.now,
  });

  final LibrarySummary summary;
  final SourcesSettings sources;
  final DateTime Function() now;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final strings = context.launcher.strings;
    final active = [
      if (sources.steam) 'Steam',
      if (sources.flatpak) 'Flatpak',
      if (sources.emulation) strings.text('Emulation'),
      if (sources.desktop) '.desktop',
    ];
    final last = summary.scan.last;
    return Row(
      children: [
        Text(
          strings.indexedItems(summary.total),
          style: style.text.catalogTotal,
        ),
        SizedBox(width: style.surfaces.consoleRowGap),
        Text('·', style: style.text.consoleMessage),
        SizedBox(width: style.surfaces.consoleRowGap),
        Expanded(
          child: Text(
            active.isEmpty
                ? strings.text('No automatic source')
                : active.join(', '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.text.consoleScreenSubtitle,
          ),
        ),
        SizedBox(width: style.surfaces.consoleRowGap),
        Flexible(
          child: Text(
            '${strings.text('Last scan')} · '
            '${last == null ? strings.text('At startup') : strings.sentence(strings.ago(last, now()))}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: style.text.consoleFooterNote,
          ),
        ),
      ],
    );
  }
}

/// The folders in one card: A opens their page, the bin asks before removing.
class _FoldersCard extends StatelessWidget {
  const _FoldersCard({
    required this.folders,
    required this.games,
    required this.focused,
  });

  final List<String> folders;
  final Map<String, int> games;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return DecoratedBox(
      decoration: style.surfaces.consoleGroupCard(focused: focused),
      child: folders.isEmpty
          ? Padding(
              padding: style.settings.groupRowPadding,
              child: Text(
                context.launcher.strings.text(
                  'No local folder configured. Add a directory containing your PC '
                  'games or ROMs.',
                ),
                style: style.text.consoleScreenSubtitle,
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, folder) in folders.indexed)
                  SizedBox(
                    height: style.settings.folderRowExtent,
                    child: GroupedLine(
                      first: index == 0,
                      last: index == folders.length - 1,
                      child: GameFolderLine(
                        folder: folder,
                        games: games[folder],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
