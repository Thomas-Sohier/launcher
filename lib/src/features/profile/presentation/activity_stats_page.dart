// Settings › Profile › Activity statistics sub-page: read-only summary of
// total play time, top played games and recent launches.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';

class ActivityStatsPage extends ConsumerStatefulWidget {
  const ActivityStatsPage({
    super.key,
    this.parentTitle,
    this.selectedIndex,
    this.fixedStats,
  });

  /// Parent category title shown in the breadcrumb (defaults to `Profile`).
  final String? parentTitle;

  /// Optional focused row index driven by Settings navigation.
  final int? selectedIndex;

  /// Frozen statistics for previews and widget tests.
  final ActivityStats? fixedStats;

  @override
  ConsumerState<ActivityStatsPage> createState() => _ActivityStatsPageState();
}

/// Number of focusable data rows rendered for [stats].
int activityStatsRowCount(ActivityStats stats) => stats.displayRowCount;

class _ActivityStatsPageState extends ConsumerState<ActivityStatsPage> {
  final ScrollController _scrollController = ScrollController();
  List<GlobalKey> _rowKeys = const [];

  @override
  void didUpdateWidget(covariant ActivityStatsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selectedIndex != oldWidget.selectedIndex) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToSelected());
    }
  }

  void _scrollToSelected() {
    if (!mounted || !_scrollController.hasClients) return;
    final index = widget.selectedIndex;
    if (index == null) return;
    if (index == 0) {
      _scrollController.scrollTo(0, motion: context.motion);
      return;
    }
    final target = index < _rowKeys.length
        ? _rowKeys[index].currentContext
        : null;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      alignment: .35,
      duration: context.motion.medium,
      curve: context.motion.standard,
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final metrics = context.style.settings;
    final strings = context.launcher.strings;
    final ActivityStats stats =
        widget.fixedStats ?? ref.watch(activityStatsProvider);
    final now = ref.watch(clockProvider)();
    final totalRows = activityStatsRowCount(stats);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: metrics.listHeadingPadding,
          child: SettingsColumn(
            child: SettingsBreadcrumb(
              parent: widget.parentTitle ?? strings.text('Profile'),
              title: strings.text('Activity statistics'),
            ),
          ),
        ),
        Expanded(
          child: totalRows == 0
              ? Center(
                  child: EmptyState(
                    icon: LucideIcons.chartColumn,
                    title: strings.text('No activity yet'),
                    message: strings.text(
                      'Launch games to track play time and recent sessions.',
                    ),
                  ),
                )
              : _buildRows(stats, now, totalRows),
        ),
      ],
    );
  }

  Widget _buildRows(ActivityStats stats, DateTime now, int totalRows) {
    final strings = context.launcher.strings;
    final style = context.style;
    final surfaces = style.surfaces;
    if (_rowKeys.length != totalRows) {
      _rowKeys = List.generate(totalRows, (_) => GlobalKey());
    }
    var row = 0;

    Widget section(String label, List<(String, String)> lines) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ConsoleSectionLabel(strings.text(label)),
        SizedBox(height: surfaces.consoleRowGap),
        DecoratedBox(
          decoration: style.connections.tableCard(focused: false),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (position, (name, value)) in lines.indexed)
                _line(
                  row++,
                  name,
                  value,
                  first: position == 0,
                  last: position == lines.length - 1,
                ),
            ],
          ),
        ),
      ],
    );

    // Built in order: each section takes the next row indices.
    final sections = [
      section('Summary', [
        (
          strings.text('Total play time'),
          strings.durationCompact(stats.totalPlayTime),
        ),
        (strings.text('Games played'), '${stats.playedGamesCount}'),
      ]),
      if (stats.topGames.isNotEmpty)
        section('Most played', [
          for (final game in stats.topGames)
            (game.title, strings.durationCompact(game.playTime)),
        ]),
      if (stats.recentLaunches.isNotEmpty)
        section('Recently launched', [
          for (final game in stats.recentLaunches)
            (
              game.title,
              switch (game.lastPlayedAt) {
                final at? => strings.ago(at, now),
                null => strings.durationCompact(game.playTime),
              },
            ),
        ]),
    ];

    return LauncherScrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: style.settings.listPadding,
        child: SettingsColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final child in sections) ...[
                SizedBox(height: surfaces.consoleSectionGap),
                child,
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _line(
    int index,
    String label,
    String value, {
    required bool first,
    required bool last,
  }) => KeyedSubtree(
    key: _rowKeys[index],
    child: Touchable(
      target: TouchItem(TouchArea.settingsRow, index),
      child: _StatLine(
        label: label,
        value: value,
        first: first,
        last: last,
        focused: widget.selectedIndex == index,
      ),
    ),
  );
}

/// A name, which may be a long game title, and its figure.
class _StatLine extends StatelessWidget {
  const _StatLine({
    required this.label,
    required this.value,
    required this.first,
    required this.last,
    required this.focused,
  });

  final String label;
  final String value;
  final bool first;
  final bool last;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final style = context.style.connections;
    return GroupedLine(
      padding: style.tableLinePadding,
      first: first,
      last: last,
      focused: focused,
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.tableValue,
            ),
          ),
          SizedBox(width: style.tableGap),
          Text(value, style: style.tableFigure),
        ],
      ),
    );
  }
}
