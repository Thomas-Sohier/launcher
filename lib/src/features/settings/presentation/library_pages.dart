// The list pages of Settings: the added applications (a category), the
// installed ones to add from, the game folders (a sub-page of Library), and the frame they share with the connection
// lists. Rows are built lazily at a fixed
// height, so a long list stays cheap and scrolling to the cursor is exact.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/application/installed_applications.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/application_cover.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// The category *Applications*: "Add an application…", then one row each.
class ApplicationsList extends StatelessWidget {
  const ApplicationsList({
    super.key,
    this.fixedNav,
    required this.category,
    required this.applications,
  });

  /// Navigation frozen for previews.
  final SettingsNavState? fixedNav;
  final CatDef category;
  final List<MenuEntry> applications;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final size = context.style.settings.thumbnailSize;
    return SettingsListPage(
      fixedNav: fixedNav,
      storageKey: 'settings-applications',
      heading: CategoryHeading(
        icon: category.icon,
        title: strings.text(category.title),
      ),
      count: applications.length + 1,
      empty: applications.isEmpty
          ? EmptyState(
              icon: category.icon,
              title: strings.text('No application added yet'),
              message: strings.text(
                'Pick a program or a .desktop file: it gets its own tile on '
                'the home screen.',
              ),
            )
          : null,
      row: (index, {required selected, required showRule}) {
        if (index == 0) {
          return LibraryRow(
            leading: const LibraryIcon(Icons.add, accent: true),
            title: strings.text('Add an application…'),
            selected: selected,
            showRule: showRule,
          );
        }
        final entry = applications[index - 1];
        return LibraryRow(
          leading: ApplicationCover(
            title: entry.title,
            picture: entry.icon,
            size: size,
          ),
          title: entry.title,
          subtitle: commandLine(entry),
          selected: selected,
          showRule: showRule,
          navigates: true,
        );
      },
    );
  }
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
    final size = context.style.settings.thumbnailSize;
    final List<InstalledApplication>? installed =
        fixedInstalled ?? ref.watch(installedApplicationsProvider).value;
    final applications = installed ?? const <InstalledApplication>[];
    return SettingsListPage(
      fixedNav: fixedNav,
      storageKey: 'settings-add-application',
      heading: PageBreadcrumb(
        parent: strings.text('Applications'),
        current: strings.text('Add an application'),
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
          return LibraryRow(
            leading: const LibraryIcon(Icons.folder_open, accent: true),
            title: strings.text('Choose a file…'),
            subtitle: strings.text('A program or a .desktop file'),
            selected: selected,
            showRule: showRule,
          );
        }
        final application = applications[index];
        return LibraryRow(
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
          showRule: showRule,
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
    return SettingsListPage(
      fixedNav: fixedNav,
      storageKey: 'settings-game-folders',
      heading: PageBreadcrumb(
        parent: strings.text('Library'),
        current: strings.text('Game folders'),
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
          return LibraryRow(
            leading: const LibraryIcon(Icons.add, accent: true),
            title: strings.text('Add a folder…'),
            selected: selected,
            showRule: showRule,
          );
        }
        final folder = folders[index - 1];
        final name = p.basename(folder);
        return LibraryRow(
          leading: const LibraryIcon(Icons.folder_outlined),
          title: name.isEmpty ? folder : name,
          subtitle: folder,
          selected: selected,
          showRule: showRule,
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
