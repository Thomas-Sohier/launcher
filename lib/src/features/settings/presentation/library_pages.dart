// The list pages of Settings: the added applications (a category), the
// installed ones to add from, the game folders (a sub-page of Library), and
// the frame they share with the connection lists. Rows are built lazily at a
// fixed height, so a long list stays cheap and scrolling to the cursor is
// exact.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart' show NavKey;
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/settings/application/library_summary_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/application_cover.dart';

/// The category *Applications*: filters and "Add an application" over the
/// configured ones.
class ApplicationsList extends ConsumerWidget {
  const ApplicationsList({
    super.key,
    this.fixedNav,
    this.fixedFilter,
    this.fixedPlayTimes,
    required this.category,
    required this.applications,
    required this.home,
  });

  /// Navigation, filter and play times frozen for previews.
  final SettingsNavState? fixedNav;
  final ApplicationFilter? fixedFilter;
  final Map<String, Duration>? fixedPlayTimes;
  final CatDef category;
  final List<MenuEntry> applications;
  final HomeSettings home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style;
    final strings = context.launcher.strings;
    final fixed = fixedNav;
    final ApplicationFilter filter =
        fixedFilter ??
        (fixed != null
            ? ApplicationFilter.all
            : ref.watch(applicationFilterProvider));
    final playTimes =
        fixedPlayTimes ??
        (fixed != null ? null : ref.watch(playTimeProvider).value) ??
        const {};
    final shown = [
      for (final (index, entry) in applications.indexed)
        if (filter.matches(entry)) (row: index + 1, entry: entry),
    ];
    final favorites = home.favoriteEntries.toSet();
    return GroupedListPage(
      fixedNav: fixed,
      storageKey: 'settings-applications',
      rows: [for (final item in shown) item.row],
      extent: style.settings.applicationRowExtent,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleCategoryHeading(
            icon: category.icon,
            title: strings.text(category.title),
            subtitle: settingsCategorySubtitle(category.title),
          ),
          Row(
            children: [
              _FilterTrack(current: filter),
              const Spacer(),
              _AddButton(fixedNav: fixed),
            ],
          ),
          SizedBox(height: style.surfaces.consoleSectionGap),
          CountedSectionLabel(
            label: 'Configured applications',
            count: strings.shownCount(shown.length),
          ),
          SizedBox(height: style.settings.rowBottomMargin),
        ],
      ),
      empty: applications.isEmpty
          ? EmptyState(
              icon: category.icon,
              title: strings.text('No application added yet'),
              message: strings.text(
                'Pick a program or a .desktop file: it gets its own tile on '
                'the home screen.',
              ),
            )
          : const _EmptyFilter(),
      line: (index) {
        final (:row, :entry) = shown[index];
        final tile = manualCatalogId(entry.id);
        return _ApplicationLine(
          entry: entry,
          row: row,
          favorite: favorites.contains(tile),
          playTime: playTimes[tile],
        );
      },
    );
  }
}

class _FilterTrack extends StatelessWidget {
  const _FilterTrack({required this.current});

  final ApplicationFilter current;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    return Container(
      padding: surfaces.consoleTrackPadding,
      decoration: surfaces.consoleFilterTrack,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final filter in ApplicationFilter.values) ...[
            if (filter.index > 0) SizedBox(width: style.space.xs),
            Touchable(
              target: TouchItem(TouchArea.settingsRow, filter),
              child: Container(
                padding: style.settings.pillPadding,
                decoration: surfaces.consoleSegment(
                  selected: filter == current,
                ),
                child: Text(
                  context.launcher.strings.text(filter.label),
                  style: style.text.consoleSegmentLabel.copyWith(
                    color: filter == current ? colors.accentOn : null,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Row 0 of the list.
class _AddButton extends ConsumerWidget {
  const _AddButton({required this.fixedNav});

  final SettingsNavState? fixedNav;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style;
    final colors = style.colors;
    final focused = fixedNav != null
        ? fixedNav!.rowIndex == 0
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex == 0));
    return Touchable(
      target: const TouchItem(
        TouchArea.settingsRow,
        SettingsRowTouch(0, NavKey.a),
      ),
      child: DecoratedBox(
        decoration: style.surfaces.consolePrimaryButton(focused: focused),
        child: Padding(
          padding: style.settings.primaryButtonPadding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.plus,
                size: style.settings.rowButtonIconSize,
                color: colors.accentOn,
              ),
              SizedBox(width: style.settings.metaGap),
              Text(
                context.launcher.strings.text('Add an application'),
                style: style.text.breadcrumbCurrent.copyWith(
                  color: colors.accentOn,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// No application passes the filter.
class _EmptyFilter extends StatelessWidget {
  const _EmptyFilter();

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final strings = context.launcher.strings;
    return DecoratedBox(
      decoration: style.surfaces.consoleGroupCard(focused: false),
      child: Padding(
        padding: style.settings.emptyStatePadding,
        child: Column(
          children: [
            Text(
              strings.text('No application in this category'),
              textAlign: TextAlign.center,
              style: style.text.consoleRowLabel,
            ),
            SizedBox(height: style.surfaces.consoleRowGap),
            Touchable(
              target: const TouchItem(
                TouchArea.settingsRow,
                SettingsRowTouch(0, NavKey.a),
              ),
              child: Text(
                strings.text('Add an installed application'),
                textAlign: TextAlign.center,
                style: style.text.breadcrumbCurrent.copyWith(
                  color: style.colors.accent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ApplicationLine extends StatelessWidget {
  const _ApplicationLine({
    required this.entry,
    required this.row,
    required this.favorite,
    required this.playTime,
  });

  final MenuEntry entry;
  final int row;
  final bool favorite;
  final Duration? playTime;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    final strings = context.launcher.strings;
    return Row(
      children: [
        OutlinedCover(title: entry.title, picture: entry.icon),
        SizedBox(width: settings.groupRowGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ApplicationTitle(
                title: entry.title,
                badge: entry.badge,
                favorite: favorite,
              ),
              SizedBox(height: settings.lineGap),
              DottedLine(
                text: applicationSource(entry, strings),
                end: playTime == null ? null : strings.playSpan(playTime!),
              ),
              SizedBox(height: settings.lineGap),
              Text(
                commandLine(entry),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.applicationCommand,
              ),
            ],
          ),
        ),
        SizedBox(width: style.surfaces.consoleInlineGap),
        LineButton(
          icon: LucideIcons.gauge,
          target: TouchItem(
            TouchArea.settingsRow,
            SettingsRowTouch(row, NavKey.y),
          ),
          filled: true,
        ),
        SizedBox(width: settings.metaGap),
        LineButton(
          icon: LucideIcons.chevronRight,
          target: TouchItem(
            TouchArea.settingsRow,
            SettingsRowTouch(row, NavKey.a),
          ),
        ),
      ],
    );
  }
}

/// Cover with a hairline on its edge.
class OutlinedCover extends StatelessWidget {
  const OutlinedCover({
    super.key,
    required this.title,
    this.picture,
    this.large = false,
  });

  final String title;
  final String? picture;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final radius = large ? style.radii.borderLg : style.radii.borderMd;
    return DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: style.settings.coverOutline(radius),
      child: ApplicationCover(
        title: title,
        picture: picture,
        size: large
            ? style.settings.coverLargeSize
            : style.settings.coverSmallSize,
        borderRadius: radius,
      ),
    );
  }
}

/// Name, star of a favourite, badge.
class ApplicationTitle extends StatelessWidget {
  const ApplicationTitle({
    super.key,
    required this.title,
    this.badge,
    this.favorite = false,
    this.large = false,
  });

  final String title;
  final String? badge;
  final bool favorite;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final gap = SizedBox(width: style.surfaces.consoleRowGap);
    return Row(
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: large
                ? style.text.consoleDialogTitle
                : style.text.applicationTitle,
          ),
        ),
        if (favorite) ...[
          gap,
          Icon(
            Icons.star_rounded,
            size: style.settings.favoriteIconSize,
            color: style.colors.accent,
          ),
        ],
        if (badge case final badge? when badge.isNotEmpty) ...[
          gap,
          Text(
            badge,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.text.consoleRowDescription,
          ),
        ],
      ],
    );
  }
}

/// Where an added application comes from, then its subtitle.
String applicationSource(MenuEntry entry, AppStrings strings) {
  final program = p.basename(entry.exec).toLowerCase();
  final source = findWindowsExecutableArg([entry.exec, ...entry.args]) != null
      ? 'Windows (.exe)'
      : switch (program) {
          'flatpak' => 'Flatpak',
          'steam' => 'Steam',
          _ => strings.text('Local application'),
        };
  return [
    source,
    if (entry.subtitle?.trim() case final subtitle? when subtitle.isNotEmpty)
      subtitle,
  ].join(' · ');
}

/// Applications › Add an application: the installed ones, then "Choose a
/// file…" for a program that is not among them.
class AddApplicationList extends ConsumerWidget {
  const AddApplicationList({super.key, this.fixedNav, this.fixedInstalled});

  /// Navigation and applications frozen for previews.
  final SettingsNavState? fixedNav;
  final List<InstalledApplication>? fixedInstalled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final style = context.style;
    final fixed = fixedNav;
    final List<InstalledApplication>? installed =
        fixedInstalled ?? ref.watch(installedApplicationsProvider).value;
    final applications = installed ?? const <InstalledApplication>[];
    final fileRow = applications.length;
    final fileFocused = fixed != null
        ? fixed.rowIndex == fileRow
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex == fileRow));
    return GroupedListPage(
      fixedNav: fixed,
      storageKey: 'settings-add-application',
      rows: [for (var i = 0; i < applications.length; i++) i],
      extent: style.settings.installedRowExtent,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ConsoleCategoryHeading(
            icon: LucideIcons.appWindow,
            title: strings.text('Applications'),
            subtitle: settingsCategorySubtitle('Applications'),
          ),
          SettingsBreadcrumb(
            parent: strings.text('Applications'),
            title: strings.text('Add an application'),
            trailing: installed == null
                ? null
                : strings.detectedCount(applications.length),
          ),
          SizedBox(height: style.surfaces.consoleSectionGap),
          const CountedSectionLabel(
            label: 'Applications installed on the system',
          ),
          SizedBox(height: style.settings.rowBottomMargin),
        ],
      ),
      empty: EmptyState(
        icon: LucideIcons.search,
        title: strings.text(
          installed == null ? 'Scanning…' : 'No applications',
        ),
        message: strings.text(
          'The applications installed on this machine appear here.',
        ),
      ),
      line: (index) =>
          _InstalledLine(application: applications[index], row: index),
      footerRow: fileRow,
      footer: Touchable(
        target: TouchItem(TouchArea.settingsRow, fileRow),
        child: ConsoleActionRow(
          icon: LucideIcons.folderOpen,
          label: strings.text('Choose a file…'),
          description: strings.text(
            'Pick an executable, an AppImage or a .desktop file',
          ),
          focused: fileFocused,
        ),
      ),
    );
  }
}

class _InstalledLine extends StatelessWidget {
  const _InstalledLine({required this.application, required this.row});

  final InstalledApplication application;
  final int row;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final settings = style.settings;
    final strings = context.launcher.strings;
    final available = application.status == InstalledStatus.available;
    return Row(
      children: [
        OutlinedCover(title: application.title, picture: application.artwork),
        SizedBox(width: settings.coverGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              ApplicationTitle(title: application.title),
              DottedLine(
                text: [
                  strings.text(switch (application.kind) {
                    CatalogSourceKind.desktop => 'Desktop',
                    CatalogSourceKind.pcGame => 'Program',
                    final kind => kind.label,
                  }),
                  // Two programs often share a name: their folder tells them
                  // apart.
                  if (application.kind == CatalogSourceKind.pcGame)
                    p.dirname(application.application.sourceId),
                ].join(' · '),
                end: switch (application.status) {
                  InstalledStatus.available => null,
                  InstalledStatus.added => strings.text('Already added'),
                  InstalledStatus.automatic => strings.text(
                    'Already on the home screen',
                  ),
                },
                endStyle: style.text.consoleRowDescription.copyWith(
                  color: colors.accent,
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: settings.coverGap),
        Touchable(
          target: TouchItem(
            TouchArea.settingsRow,
            SettingsRowTouch(row, NavKey.a),
          ),
          child: DecoratedBox(
            decoration: settings.addButton(enabled: available),
            child: Padding(
              padding: settings.primaryButtonPadding,
              child: Text(
                strings.text(available ? 'Add' : 'Added'),
                style: style.text.consoleSegmentLabel.copyWith(
                  color: available ? colors.accent : colors.textSubtle,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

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
          ConsoleCategoryHeading(
            icon: LucideIcons.gamepad2,
            title: strings.text('Library'),
            subtitle: settingsCategorySubtitle('Library'),
          ),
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
      line: (index) => GameFolderLine(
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
              DottedLine(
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

/// A heading that stays put over [count] rows scrolling with the cursor.
class SettingsListPage extends ConsumerStatefulWidget {
  const SettingsListPage({
    super.key,
    required this.fixedNav,
    required this.storageKey,
    required this.heading,
    required this.count,
    required this.row,
    this.empty,
  });

  final SettingsNavState? fixedNav;

  /// Keeps the scroll position across a visit to a sub-page.
  final String storageKey;
  final Widget heading;
  final int count;
  final Widget Function(
    int index, {
    required bool selected,
    required bool showRule,
  })
  row;

  /// Shown under the rows while there is nothing to list.
  final Widget? empty;

  @override
  ConsumerState<SettingsListPage> createState() => _SettingsListPageState();
}

class _SettingsListPageState extends ConsumerState<SettingsListPage> {
  final ScrollController _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _follow(false));
    if (widget.fixedNav == null) {
      ref.listenManual(
        settingsNavProvider.select((n) => n.rowIndex),
        (_, _) =>
            WidgetsBinding.instance.addPostFrameCallback((_) => _follow(true)),
      );
    }
  }

  /// Brings the focused row into view, with half a row of what comes next.
  void _follow(bool animate) {
    if (!mounted || !_scroll.hasClients) return;
    final SettingsNavState nav =
        widget.fixedNav ?? ref.read(settingsNavProvider);
    final row = nav.rowIndex;
    if (row == null) return;
    final metrics = context.style.settings;
    final extent = metrics.libraryRowExtent;
    final position = _scroll.position;
    final top = metrics.listPadding.top + row * extent;
    var offset = position.pixels;
    final lowest = top + extent * 1.5 - position.viewportDimension;
    final highest = top - extent / 2;
    if (offset > highest) offset = highest;
    if (offset < lowest) offset = lowest;
    offset = offset.clamp(0.0, position.maxScrollExtent);
    if (offset == position.pixels) return;
    // Without animation: opened there, not scrolled there.
    final motion = animate
        ? context.motion
        : const LauncherMotion(enabled: false);
    _scroll.scrollTo(offset, motion: motion);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final metrics = context.style.settings;
    final empty = widget.empty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: metrics.listHeadingPadding, child: widget.heading),
        Expanded(
          child: LauncherScrollbar(
            controller: _scroll,
            child: CustomScrollView(
              key: PageStorageKey(widget.storageKey),
              controller: _scroll,
              slivers: [
                SliverPadding(
                  padding: metrics.listPadding,
                  sliver: SliverFixedExtentList.builder(
                    itemExtent: metrics.libraryRowExtent,
                    itemCount: widget.count,
                    itemBuilder: (context, index) => _RowHost(
                      fixedNav: widget.fixedNav,
                      index: index,
                      showRule: index < widget.count - 1,
                      row: widget.row,
                    ),
                  ),
                ),
                if (empty != null) SliverToBoxAdapter(child: empty),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Subscribes only to whether this row holds the cursor.
class _RowHost extends ConsumerWidget {
  const _RowHost({
    required this.fixedNav,
    required this.index,
    required this.showRule,
    required this.row,
  });

  final SettingsNavState? fixedNav;
  final int index;
  final bool showRule;
  final Widget Function(
    int index, {
    required bool selected,
    required bool showRule,
  })
  row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fixed = fixedNav;
    final selected = fixed != null
        ? fixed.rowIndex == index
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex == index));
    return Touchable(
      target: TouchItem(TouchArea.settingsRow, index),
      child: row(index, selected: selected, showRule: showRule),
    );
  }
}

/// Rounded console card row for Applications, Library folders and Connections.
class ConsoleListCardRow extends StatelessWidget {
  const ConsoleListCardRow({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.subtitleMono,
    this.badgeText,
    this.trailing,
    this.selected = false,
    this.active = false,
    this.navigates = false,
  });

  final Widget leading;
  final String title;
  final String? subtitle;
  final String? subtitleMono;
  final String? badgeText;
  final Widget? trailing;
  final bool selected;
  final bool active;
  final bool navigates;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    return Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
      child: ConsoleCard(
        focused: selected,
        active: active,
        child: Row(
          children: [
            leading,
            SizedBox(width: surfaces.consoleInlineGap * 1.5),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.consoleRowLabel,
                        ),
                      ),
                      if (badgeText != null) ...[
                        SizedBox(width: surfaces.consoleInlineGap),
                        Text(
                          badgeText!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.consoleTileStatus.copyWith(
                            color: active ? colors.accent : colors.textSubtle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(
                      subtitle!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleRowDescription,
                    ),
                  if (subtitleMono != null && subtitleMono!.isNotEmpty)
                    Text(
                      subtitleMono!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleSubtitleMono,
                    ),
                ],
              ),
            ),
            if (trailing != null) ...[
              SizedBox(width: surfaces.consoleInlineGap),
              trailing!,
            ],
            if (navigates) ...[
              SizedBox(width: surfaces.consoleSmallGap),
              Icon(
                LucideIcons.chevronRight,
                size: surfaces.consoleChevronSize,
                color: selected ? colors.onSurface : colors.muted,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
