// Settings › Applications: filters and "Add an application" over the
// configured applications, plus shared cover/title/source helpers.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart' show NavKey;
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/artwork_search/application/artwork_search_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_provider.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/presentation/application_meta.dart'
    as catalog_meta;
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
    this.fixedPlayTimes,
    required this.category,
    required this.applications,
    required this.home,
  });

  /// Navigation and play times frozen for previews; the filter is then *All*.
  final SettingsNavState? fixedNav;
  final Map<String, Duration>? fixedPlayTimes;
  final CatDef category;
  final List<MenuEntry> applications;
  final HomeSettings home;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style;
    final strings = context.launcher.strings;
    final fixed = fixedNav;
    final ApplicationFilter filter = fixed != null
        ? ApplicationFilter.all
        : ref.watch(applicationFilterProvider);
    final playTimes =
        fixedPlayTimes ??
        (fixed != null ? null : ref.watch(playTimeProvider).value) ??
        const {};
    final detected = fixed != null
        ? const <CatalogApplication>[]
        : ref.watch(detectedApplicationsProvider);
    final shown = <({int row, MenuEntry? entry, CatalogApplication? app})>[
      for (final (index, entry) in applications.indexed)
        if (filter.matches(entry)) (row: index + 1, entry: entry, app: null),
      for (final (index, app) in detected.indexed)
        if (filter.matchesCatalog(app))
          (row: applications.length + 1 + index, entry: null, app: app),
    ];
    final favorites = home.favoriteEntries.toSet();
    final isEmpty = applications.isEmpty && detected.isEmpty;
    return GroupedListPage(
      fixedNav: fixed,
      storageKey: 'settings-applications',
      rows: [for (final item in shown) item.row],
      extent: style.settings.applicationRowExtent,
      header: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SettingsCategoryHeading(category.id),
          Wrap(
            spacing: style.settings.metaGap,
            runSpacing: style.settings.metaGap,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _FilterTrack(current: filter),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (fixed == null) ...[
                    _SyncLibraryButton(fixedNav: fixed),
                    SizedBox(width: style.settings.metaGap),
                  ],
                  _AddButton(fixedNav: fixed),
                ],
              ),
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
      empty: isEmpty
          ? EmptyState(
              icon: category.icon,
              title: strings.text('No application added yet'),
              message: strings.text(
                'Pick a program or a .desktop file: it gets its own tile on '
                'the home screen.',
              ),
            )
          : const _EmptyFilter(),
      line: (index, {required focused}) {
        final (:row, :entry, :app) = shown[index];
        if (entry != null) {
          final tile = manualCatalogId(entry.id);
          return _ApplicationLine(
            entry: entry,
            row: row,
            favorite: favorites.contains(tile),
            playTime: playTimes[tile],
          );
        }
        final detectedApp = app!;
        return _CatalogApplicationLine(
          app: detectedApp,
          row: row,
          favorite: favorites.contains(detectedApp.id),
          playTime: playTimes[detectedApp.id],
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

/// Row -1 of the list, beside [_AddButton] (row 0).
class _SyncLibraryButton extends ConsumerWidget {
  const _SyncLibraryButton({required this.fixedNav});

  final SettingsNavState? fixedNav;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style;
    final colors = style.colors;
    final strings = context.launcher.strings;
    final progress = ref.watch(librarySyncProgressProvider);
    final focused = fixedNav != null
        ? fixedNav!.rowIndex == -1
        : ref.watch(settingsNavProvider.select((n) => n.rowIndex == -1));
    final label = progress != null
        ? '${strings.text('Syncing…')} ${progress.done}/${progress.total}'
        : strings.text('Sync library');
    return Touchable(
      target: const TouchItem(
        TouchArea.settingsRow,
        SettingsRowTouch(-1, NavKey.a),
      ),
      child: DecoratedBox(
        decoration: style.surfaces.consoleCard(focused: focused),
        child: Padding(
          padding: style.settings.primaryButtonPadding,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                LucideIcons.refreshCw,
                size: style.settings.rowButtonIconSize,
                color: colors.accent,
              ),
              SizedBox(width: style.settings.metaGap),
              Text(label, style: style.text.breadcrumbCurrent),
            ],
          ),
        ),
      ),
    );
  }
}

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
              DottedLine.cut(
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

class _CatalogApplicationLine extends StatelessWidget {
  const _CatalogApplicationLine({
    required this.app,
    required this.row,
    required this.favorite,
    required this.playTime,
  });

  final CatalogApplication app;
  final int row;
  final bool favorite;
  final Duration? playTime;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final strings = context.launcher.strings;
    final played = playTime == null || playTime! < const Duration(minutes: 1)
        ? null
        : strings.playSpan(playTime!);
    return Row(
      children: [
        OutlinedCover(title: app.title, artwork: app.artwork),
        SizedBox(width: style.settings.coverGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      app.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleRowLabel,
                    ),
                  ),
                  if (favorite) ...[
                    SizedBox(width: style.settings.metaGap),
                    Icon(
                      FilledIcons.favorite,
                      size: style.settings.rowButtonIconSize,
                      color: style.colors.accent,
                    ),
                  ],
                ],
              ),
              SizedBox(height: style.settings.metaGap),
              Text(
                [
                  catalog_meta.applicationSource(app, strings),
                  if (played != null) played,
                ].where((s) => s.isNotEmpty).join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleRowDescription,
              ),
            ],
          ),
        ),
        Touchable(
          target: TouchItem(
            TouchArea.settingsRow,
            SettingsRowTouch(row, NavKey.y),
          ),
          child: Icon(
            LucideIcons.gauge,
            size: style.settings.rowButtonIconSize,
            color: style.colors.muted,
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
    this.artwork,
    this.large = false,
  });

  final String title;
  final String? picture;
  final Uri? artwork;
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
        artwork: artwork,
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
            FilledIcons.favorite,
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
