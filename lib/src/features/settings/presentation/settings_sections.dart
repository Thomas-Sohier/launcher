// The parts of the Settings pages that are more than a list of rows: heading,
// profile, accents.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/features/catalog/application/catalog_source_of.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/status_bar.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';
import 'package:switch_launcher/src/features/profile/models/profile_avatar.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/features/system/models/system_info.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// The accents offered in Settings › Appearance, three per line. One that comes
/// from the configuration and is none of them is shown first. The cursor stops
/// on the whole block; A enters it, and the ring then goes from colour to
/// colour while the check stays on the one in use.
class AccentSwatchGrid extends StatelessWidget {
  const AccentSwatchGrid({super.key, required this.row});

  final SettingsRowState row;

  static const _columns = RowLook.swatchColumns;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final gap = context.style.surfaces.consoleRowGap;
    final tiles = [
      if (row.min < 0)
        _tile(context, -1, strings.text('Custom'), row.settings.accent),
      for (final (index, choice) in settingsAccentChoices.indexed)
        _tile(context, index, strings.text(choice.label), choice.color),
    ];
    final surfaces = context.style.surfaces;
    final decoration = surfaces.consoleSwatches(
      focused: row.focused && !row.editing,
    );
    final grid = Column(
      children: [
        for (var start = 0; start < tiles.length; start += _columns) ...[
          if (start > 0) SizedBox(height: gap),
          Row(
            children: [
              for (var i = start; i < start + _columns; i++) ...[
                if (i > start) SizedBox(width: gap),
                Expanded(
                  child: i < tiles.length ? tiles[i] : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ],
      ],
    );
    return AnimatedContainer(
      duration: context.motion.fast,
      curve: context.motion.standard,
      // The ring is wider than the line: the colours must not move.
      padding: surfaces.consoleDetailsPadding.subtract(decoration.padding),
      decoration: decoration,
      child: grid,
    );
  }

  /// Position of the saved colour.
  int? get _inUse => row.def.editor?.position(row.settings);

  Widget _tile(BuildContext context, int position, String label, Color color) {
    final style = context.style;
    final surfaces = style.surfaces;
    final aimed = row.editing && row.position == position;
    final active = position == (row.editing ? _inUse : row.position);
    final onChanged = row.onChanged;
    return ConsoleCard(
      focused: aimed,
      active: active,
      onTap: onChanged == null ? null : () => onChanged(position),
      child: Row(
        children: [
          ClipOval(
            child: ColoredBox(
              color: color,
              child: SizedBox.square(dimension: surfaces.consoleIconSize),
            ),
          ),
          SizedBox(width: surfaces.consoleIconGap),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleTileLabel,
            ),
          ),
          if (active)
            Icon(
              LucideIcons.check,
              size: surfaces.consoleChevronSmallSize,
              color: style.colors.accent,
            ),
        ],
      ),
    );
  }
}

/// Settings › Profile: who plays, on what, and for how long.
class ProfileSection extends StatelessWidget {
  const ProfileSection({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _ProfileReading(
        builder: (user, stats, system) =>
            ProfileHeaderCard(user: user, stats: stats, system: system),
      ),
      SizedBox(height: context.style.surfaces.consoleSectionGap),
      const SettingsRows(
        builders: {SettingsRowId.activityStatistics: _activity},
      ),
    ],
  );

  static Widget _activity(BuildContext context, SettingsRowState row) =>
      _ProfileReading(
        builder: (user, stats, system) =>
            ActivityCard(stats: stats, focused: row.focused),
      );
}

/// Subscribes one card to what it shows, so a late reading leaves the rows
/// alone.
class _ProfileReading extends ConsumerWidget {
  const _ProfileReading({required this.builder});

  final Widget Function(
    UserSettings user,
    ActivityStats stats,
    SystemInfo system,
  )
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = SettingsRowsScope.of(context);
    (ActivityStats, SystemInfo) read(SettingsView view) =>
        (view.activityStats, view.system);
    final (stats, system) = switch (scope.preview) {
      final preview? => read(preview.view),
      null => ref.watch(settingsViewProvider.select(read)),
    };
    return builder(scope.settings.user, stats, system);
  }
}

/// Picture, name, machine and totals of the player.
class ProfileHeaderCard extends StatelessWidget {
  const ProfileHeaderCard({
    super.key,
    required this.user,
    required this.stats,
    required this.system,
  });

  final UserSettings user;
  final ActivityStats stats;
  final SystemInfo system;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    final strings = context.launcher.strings;
    final name = user.name.trim();
    final machine = [
      for (final part in [system.machine, system.operatingSystem])
        if (part != null && part.trim().isNotEmpty) part.trim(),
    ].join(' · ');
    return Container(
      decoration: style.surfaces.consoleGroupCard(focused: false),
      padding: settings.profileCardPadding,
      child: Row(
        children: [
          UserAvatar(
            userName: name,
            avatar: parseProfileAvatar(user.avatar),
            size: settings.profileAvatarSize,
            accented: true,
          ),
          SizedBox(width: settings.profileCardGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name.isEmpty ? strings.text('Not set') : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleTopBarTitle,
                ),
                if (machine.isNotEmpty)
                  Text(
                    machine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleScreenSubtitle,
                  ),
              ],
            ),
          ),
          SizedBox(width: settings.profileCardGap),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                strings.durationCompact(stats.totalPlayTime),
                style: style.text.profileTotal,
              ),
              Text(
                strings.titleCount(stats.playedGamesCount),
                style: style.text.profileCount,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The most played applications; the row opens the whole statistics.
class ActivityCard extends StatelessWidget {
  const ActivityCard({super.key, required this.stats, required this.focused});

  static const _shown = 4;

  final ActivityStats stats;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final strings = context.launcher.strings;
    final games = stats.topGames.take(_shown).toList();
    final padding = style.settings.activityRowPadding;
    return Container(
      decoration: style.surfaces.consoleGroupCard(focused: focused),
      padding: EdgeInsets.zero,
      child: games.isEmpty
          ? Padding(
              padding: padding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.text('No activity yet'),
                    style: style.text.activityTitle,
                  ),
                  Text(
                    strings.text(
                      'Launch games to track play time and recent sessions.',
                    ),
                    style: style.text.activitySource,
                  ),
                ],
              ),
            )
          : Column(
              children: [
                for (final (index, game) in games.indexed) ...[
                  if (index > 0) const Rule(),
                  Padding(
                    padding: padding,
                    child: Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Flexible(
                                child: Text(
                                  game.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: style.text.activityTitle,
                                ),
                              ),
                              if (catalogSourceOf(game.id)
                                  case final source?) ...[
                                SizedBox(
                                  width: style.surfaces.consoleInlineGap,
                                ),
                                Text(
                                  strings.text(source.label),
                                  style: style.text.activitySource,
                                ),
                              ],
                            ],
                          ),
                        ),
                        SizedBox(width: style.surfaces.consoleInlineGap),
                        Text(
                          strings.durationCompact(game.playTime),
                          style: style.text.activityTime,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

/// Heading of the category [id], as the schema names it: for the pages drawn
/// over a category.
class SettingsCategoryHeading extends StatelessWidget {
  const SettingsCategoryHeading(this.id, {super.key});

  final SettingsCategoryId id;

  @override
  Widget build(BuildContext context) {
    final category = kSettingsSchema.firstWhere((c) => c.id == id);
    return ConsoleCategoryHeading(
      icon: category.icon,
      title: context.launcher.strings.text(category.label),
      subtitle: category.subtitle,
    );
  }
}

/// Shared console category heading (icon badge, optional breadcrumb parent,
/// title and subtitle) used by Settings categories and sub-views.
class ConsoleCategoryHeading extends StatelessWidget {
  const ConsoleCategoryHeading({
    super.key,
    required this.icon,
    required this.title,
    this.parent,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? parent;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final settings = style.settings;
    final parent = this.parent;
    return Padding(
      padding: EdgeInsets.only(bottom: settings.headingBottomPadding),
      child: Row(
        children: [
          Container(
            width: settings.headingBadgeSize,
            height: settings.headingBadgeSize,
            decoration: surfaces.consoleHeadingBadge,
            child: Icon(
              icon,
              size: settings.headingIconSize,
              color: colors.accent,
            ),
          ),
          SizedBox(width: settings.headingGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (parent != null)
                  Touchable(
                    target: const TouchKey(NavKey.b),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          LucideIcons.chevronLeft,
                          size: surfaces.consoleChevronSize,
                          color: colors.accent,
                        ),
                        Text(parent, style: style.text.consoleRowDescription),
                      ],
                    ),
                  ),
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleScreenTitle,
                ),
                if (subtitle != null)
                  Text(
                    context.launcher.strings.text(subtitle!),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleScreenSubtitle,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
