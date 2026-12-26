// The list pages of Settings: the added applications (a category), the
// installed ones to add from, the game folders (a sub-page of Library), and
// the frame they share with the connection lists. Rows are built lazily at a
// fixed height, so a long list stays cheap and scrolling to the cursor is
// exact.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_sections.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/application_cover.dart';

enum _AppFilter { all, games, media, apps }

/// The category *Applications*: filter chips + "+ Add an application" CTA in
/// the header toolbar, then lazy rounded cards with 48×48 cover art.
class ApplicationsList extends ConsumerStatefulWidget {
  const ApplicationsList({
    super.key,
    this.fixedNav,
    required this.category,
    required this.applications,
    this.favoriteEntries = const [],
  });

  /// Navigation frozen for previews.
  final SettingsNavState? fixedNav;
  final CatDef category;
  final List<MenuEntry> applications;
  final List<String> favoriteEntries;

  @override
  ConsumerState<ApplicationsList> createState() => _ApplicationsListState();
}

class _ApplicationsListState extends ConsumerState<ApplicationsList> {
  final ScrollController _scroll = ScrollController();
  _AppFilter _filter = _AppFilter.all;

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

  void _follow(bool animate) {
    if (!mounted || !_scroll.hasClients) return;
    final SettingsNavState nav =
        widget.fixedNav ?? ref.read(settingsNavProvider);
    final row = nav.rowIndex;
    if (row == null) return;
    final motion = animate
        ? context.motion
        : const LauncherMotion(enabled: false);
    if (row <= 0) {
      _scroll.scrollTo(0, motion: motion);
      return;
    }
    final metrics = context.style.settings;
    final extent = metrics.libraryRowExtent;
    final position = _scroll.position;
    final listIndex = row - 1;
    final top = metrics.listPadding.top + listIndex * extent;
    var offset = position.pixels;
    final lowest = top + extent * 1.5 - position.viewportDimension;
    final highest = top - extent / 2;
    if (offset > highest) offset = highest;
    if (offset < lowest) offset = lowest;
    offset = offset.clamp(0.0, position.maxScrollExtent);
    if (offset == position.pixels) return;
    _scroll.scrollTo(offset, motion: motion);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _matchesFilter(MenuEntry entry) {
    if (_filter == _AppFilter.all) return true;
    final bag =
        '${entry.title} ${entry.subtitle ?? ''} ${entry.badge ?? ''} ${entry.exec}'
            .toLowerCase();
    final isMedia =
        bag.contains('kodi') ||
        bag.contains('plex') ||
        bag.contains('jellyfin') ||
        bag.contains('youtube') ||
        bag.contains('vacuumtube') ||
        bag.contains('media') ||
        bag.contains('média') ||
        bag.contains('tv');
    final isApp =
        bag.contains('firefox') ||
        bag.contains('chrome') ||
        bag.contains('browser') ||
        bag.contains('moonlight') ||
        bag.contains('nightjar') ||
        bag.contains('discord') ||
        bag.contains('heroic') ||
        bag.contains('web') ||
        bag.contains('pc');
    return switch (_filter) {
      _AppFilter.all => true,
      _AppFilter.media => isMedia,
      _AppFilter.apps => isApp && !isMedia,
      _AppFilter.games => !isMedia && !isApp,
    };
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final metrics = style.settings;
    final strings = context.launcher.strings;

    final filtered = [
      for (final (idx, entry) in widget.applications.indexed)
        if (_matchesFilter(entry)) (rowIndex: idx + 1, entry: entry),
    ];
    final coverSize = style.settings.thumbnailSize * .72;

    final fixedNav = widget.fixedNav;
    final bool addFocused = fixedNav != null
        ? fixedNav.rowIndex == 0
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex == 0));

    final favorites = widget.favoriteEntries.toSet();

    void openAddApplication() {
      if (fixedNav != null) return;
      ref.read(settingsNavProvider.notifier)
        ..selectRow(0)
        ..openAddApplication();
    }

    void openGamePerf() {
      if (fixedNav != null) return;
      final perfCategory = kSettingsSchema.indexWhere(
        (c) => c.embedsGameConfig,
      );
      if (perfCategory >= 0) {
        ref.read(settingsNavProvider.notifier).selectCategory(perfCategory);
      } else {
        ref.read(settingsNavProvider.notifier).openGameConfig();
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: metrics.listHeadingPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ConsoleCategoryHeading(
                icon: widget.category.icon,
                title: strings.text(widget.category.title),
                subtitle: settingsCategorySubtitle(widget.category.title),
              ),
              Row(
                children: [
                  Container(
                    padding: surfaces.consoleTrackPadding,
                    decoration: surfaces.consoleSegmentedTrack,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final (idx, tab) in [
                          (
                            id: _AppFilter.all,
                            label: strings.isFrench ? 'Toutes' : 'All',
                          ),
                          (id: _AppFilter.games, label: strings.text('Games')),
                          (id: _AppFilter.media, label: strings.text('Media')),
                          (id: _AppFilter.apps, label: strings.text('Apps')),
                        ].indexed) ...[
                          if (idx > 0)
                            SizedBox(width: surfaces.consoleSmallGap * .6),
                          _FilterChipPill(
                            label: tab.label,
                            active: _filter == tab.id,
                            onTap: () => setState(() => _filter = tab.id),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Spacer(),
                  Touchable(
                    target: const TouchItem(TouchArea.settingsRow, 0),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: openAddApplication,
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: surfaces.consoleInlineGap * 1.4,
                          vertical: surfaces.consoleSmallGap * 1.3,
                        ),
                        decoration: surfaces.consoleCard(
                          focused: addFocused,
                          fill: colors.accent,
                          borderRadius: style.radii.borderSm,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.add_rounded,
                              size: surfaces.consoleIconSize * .9,
                              color: colors.accentOn,
                            ),
                            SizedBox(width: surfaces.consoleSmallGap),
                            Text(
                              strings.text('Add an application'),
                              style: style.text.consoleSegmentLabel.copyWith(
                                color: colors.accentOn,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              SizedBox(height: surfaces.consoleSectionGap * .85),
              Row(
                children: [
                  Expanded(
                    child: ConsoleSectionLabel(
                      strings.text('Configured applications'),
                    ),
                  ),
                  SizedBox(width: surfaces.consoleInlineGap),
                  Text(
                    strings.isFrench
                        ? '${filtered.length} affichée${filtered.length > 1 ? 's' : ''}'
                        : '${filtered.length} shown',
                    style: style.text.consoleSubtitleMono.copyWith(
                      color: colors.textSubtle,
                    ),
                  ),
                ],
              ),
              SizedBox(height: surfaces.consoleSmallGap),
            ],
          ),
        ),
        Expanded(
          child: Scrollbar(
            controller: _scroll,
            child: CustomScrollView(
              key: const PageStorageKey('settings-applications'),
              controller: _scroll,
              slivers: [
                if (widget.applications.isEmpty)
                  SliverToBoxAdapter(
                    child: EmptyState(
                      icon: widget.category.icon,
                      title: strings.text('No application added yet'),
                      message: strings.text(
                        'Pick a program or a .desktop file: it gets its own tile on '
                        'the home screen.',
                      ),
                    ),
                  )
                else if (filtered.isEmpty)
                  SliverPadding(
                    padding: metrics.listPadding,
                    sliver: SliverToBoxAdapter(
                      child: ConsoleCard(
                        child: Column(
                          children: [
                            Text(
                              strings.text('No application in this category'),
                              style: style.text.consoleRowLabel,
                            ),
                            SizedBox(height: surfaces.consoleSmallGap),
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () =>
                                  setState(() => _filter = _AppFilter.all),
                              child: Text(
                                strings.text('Show all applications'),
                                style: style.text.consoleRowDescription
                                    .copyWith(color: colors.accent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: metrics.listPadding,
                    sliver: SliverFixedExtentList.builder(
                      itemExtent: metrics.libraryRowExtent,
                      itemCount: filtered.length,
                      itemBuilder: (context, index) {
                        final item = filtered[index];
                        final entry = item.entry;
                        final isFav =
                            favorites.contains(entry.id) ||
                            favorites.contains('manual:${entry.id}');
                        return _RowHost(
                          fixedNav: widget.fixedNav,
                          index: item.rowIndex,
                          showRule: index < filtered.length - 1,
                          row: (_, {required selected, required showRule}) =>
                              _ApplicationCardRow(
                                entry: entry,
                                coverSize: coverSize,
                                isFavorite: isFav,
                                selected: selected,
                                onOpenPerf: fixedNav != null
                                    ? null
                                    : openGamePerf,
                              ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _FilterChipPill extends StatelessWidget {
  const _FilterChipPill({
    required this.label,
    required this.active,
    required this.onTap,
  });

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: surfaces.consoleInlineGap * 1.2,
          vertical: surfaces.consoleSmallGap * .95,
        ),
        decoration: surfaces.consoleSegment(selected: active),
        child: Text(
          label,
          style: style.text.consoleSegmentLabel.copyWith(
            color: active ? colors.accentOn : colors.segmentInactiveText,
          ),
        ),
      ),
    );
  }
}

class _ApplicationCardRow extends StatelessWidget {
  const _ApplicationCardRow({
    required this.entry,
    required this.coverSize,
    required this.isFavorite,
    required this.selected,
    this.onOpenPerf,
  });

  final MenuEntry entry;
  final double coverSize;
  final bool isFavorite;
  final bool selected;
  final VoidCallback? onOpenPerf;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final perfButtonSize = surfaces.consoleIconSize * 1.65;
    final sourceLabel = _inferSourceMeta(entry, strings);
    final cmd = commandLine(entry);

    return Padding(
      padding: EdgeInsets.only(bottom: surfaces.consoleRowGap),
      child: ConsoleCard(
        focused: selected,
        padding: EdgeInsets.symmetric(
          horizontal: surfaces.consoleCardPadding.horizontal * .5,
          vertical: surfaces.consoleSmallGap * 1.2,
        ),
        child: Row(
          children: [
            ApplicationCover(
              title: entry.title,
              picture: entry.icon,
              size: coverSize,
            ),
            SizedBox(width: surfaces.consoleInlineGap * 1.4),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          entry.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.consoleRowLabel,
                        ),
                      ),
                      if (isFavorite) ...[
                        SizedBox(width: surfaces.consoleSmallGap),
                        Icon(
                          Icons.star_rounded,
                          size: surfaces.consoleIconSize * .78,
                          color: colors.accent,
                        ),
                      ],
                      if (entry.badge case final badge?
                          when badge.isNotEmpty) ...[
                        SizedBox(width: surfaces.consoleSmallGap * 1.2),
                        Text(
                          badge,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.consoleTileStatus.copyWith(
                            color: colors.textSubtle,
                          ),
                        ),
                      ],
                    ],
                  ),
                  Text(
                    sourceLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleRowDescription,
                  ),
                  if (cmd.isNotEmpty)
                    Text(
                      cmd,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleSubtitleMono.copyWith(
                        color: colors.textSubtle,
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onOpenPerf,
              child: Container(
                width: perfButtonSize,
                height: perfButtonSize,
                decoration: surfaces.quickTile(on: false),
                child: Icon(
                  Icons.speed_rounded,
                  size: surfaces.consoleIconSize * .85,
                  color: colors.muted,
                ),
              ),
            ),
            SizedBox(width: surfaces.consoleSmallGap),
            Icon(
              Icons.chevron_right_rounded,
              size: surfaces.consoleChevronSize,
              color: selected ? colors.onSurface : colors.muted,
            ),
          ],
        ),
      ),
    );
  }
}

String _inferSourceMeta(MenuEntry entry, AppStrings strings) {
  final exec = entry.exec.toLowerCase();
  final source = exec.contains('flatpak')
      ? 'Flatpak'
      : exec.contains('steam')
      ? 'Steam'
      : exec.contains('umu-run') ||
            exec.contains('wine') ||
            exec.endsWith('.exe')
      ? 'Windows (.exe)'
      : strings.text('Local application');
  final sub = entry.subtitle?.trim();
  if (sub != null && sub.isNotEmpty) return '$source · $sub';
  return source;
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
    final size = context.style.settings.thumbnailSize * .72;
    final List<InstalledApplication>? installed =
        fixedInstalled ?? ref.watch(installedApplicationsProvider).value;
    final applications = installed ?? const <InstalledApplication>[];
    return SettingsListPage(
      fixedNav: fixedNav,
      storageKey: 'settings-add-application',
      heading: ConsoleCategoryHeading(
        icon: Icons.apps_rounded,
        parent: strings.text('Applications'),
        title: strings.text('Add an application'),
      ),
      count: applications.length + 1,
      empty: applications.isEmpty
          ? EmptyState(
              icon: Icons.search_rounded,
              title: strings.text(
                installed == null ? 'Scanning…' : 'No applications',
              ),
              message: strings.text(
                'The applications installed on this machine appear here.',
              ),
            )
          : null,
      row: (index, {required selected, required showRule}) {
        if (index == applications.length) {
          return ConsoleListCardRow(
            leading: _AccentIconBadge(
              icon: Icons.folder_open,
              accent: true,
              size: size,
            ),
            title: strings.text('Choose a file…'),
            subtitle: strings.text('A program or a .desktop file'),
            selected: selected,
          );
        }
        final application = applications[index];
        return ConsoleListCardRow(
          leading: ApplicationCover(
            title: application.title,
            picture: application.artwork,
            size: size,
          ),
          title: application.title,
          subtitle: [
            strings.text(switch (application.kind) {
              CatalogSourceKind.desktop => 'Desktop',
              CatalogSourceKind.pcGame => 'Program',
              final kind => kind.label,
            }),
            if (_statusLabel(application.status) case final status?)
              strings.text(status),
            // Two programs often share a name: their folder tells them apart.
            if (application.kind == CatalogSourceKind.pcGame)
              p.dirname(application.application.sourceId),
          ].join(' · '),
          selected: selected,
        );
      },
    );
  }
}

String? _statusLabel(InstalledStatus status) => switch (status) {
  InstalledStatus.available => null,
  InstalledStatus.added => 'Already added',
  InstalledStatus.automatic => 'Already on the home screen',
};

/// Library › Game folders: "Add a folder…", then the folders.
class GameFoldersList extends StatelessWidget {
  const GameFoldersList({super.key, this.fixedNav, required this.folders});

  final SettingsNavState? fixedNav;
  final List<String> folders;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final size = context.style.settings.thumbnailSize * .72;
    return SettingsListPage(
      fixedNav: fixedNav,
      storageKey: 'settings-game-folders',
      heading: ConsoleCategoryHeading(
        icon: Icons.videogame_asset_outlined,
        parent: strings.text('Library'),
        title: strings.text('Game folders'),
      ),
      count: folders.length + 1,
      empty: folders.isEmpty
          ? EmptyState(
              icon: Icons.folder_open,
              title: strings.text('No folders'),
              message: strings.text(
                'Every game found in these folders gets a tile on the home '
                'screen.',
              ),
            )
          : null,
      row: (index, {required selected, required showRule}) {
        if (index == 0) {
          return ConsoleListCardRow(
            leading: _AccentIconBadge(
              icon: Icons.add,
              accent: true,
              size: size,
            ),
            title: strings.text('Add a folder…'),
            selected: selected,
          );
        }
        final folder = folders[index - 1];
        final name = p.basename(folder);
        return ConsoleListCardRow(
          leading: _AccentIconBadge(icon: Icons.folder_outlined, size: size),
          title: name.isEmpty ? folder : name,
          subtitleMono: folder,
          selected: selected,
        );
      },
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
          child: Scrollbar(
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
                Icons.chevron_right_rounded,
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

class _AccentIconBadge extends StatelessWidget {
  const _AccentIconBadge({required this.icon, this.accent = false, this.size});

  final IconData icon;
  final bool accent;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final dim = size ?? style.settings.thumbnailSize;
    return Container(
      width: dim,
      height: dim,
      decoration: accent
          ? surfaces.consoleCardActive(
              focused: false,
              borderRadius: style.radii.borderSm,
            )
          : surfaces.consoleCoverFallback.copyWith(
              borderRadius: style.radii.borderSm,
            ),
      child: Icon(
        icon,
        size: surfaces.consoleIconSize,
        color: accent ? colors.accent : colors.muted,
      ),
    );
  }
}
