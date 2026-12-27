// Settings › Profile › Activity statistics sub-page: read-only summary of
// total play time, top played games and recent launches.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/profile/application/activity_stats_provider.dart';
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
          child: PageBreadcrumb(
            parent: widget.parentTitle ?? strings.text('Profile'),
            current: strings.text('Activity statistics'),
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
    final metrics = context.style.settings;
    if (_rowKeys.length != totalRows) {
      _rowKeys = List.generate(totalRows, (_) => GlobalKey());
    }
    final selected = widget.selectedIndex;
    var row = 0;

    Widget item({
      required String label,
      required String value,
      required bool showRule,
    }) {
      final index = row++;
      return KeyedSubtree(
        key: _rowKeys[index],
        child: Touchable(
          target: TouchItem(TouchArea.settingsRow, index),
          child: SettingRow(
            label: label,
            selected: selected == index,
            showRule: showRule,
            value: SettingValue(text: value, readOnly: true),
          ),
        ),
      );
    }

    return LauncherScrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: EdgeInsets.fromLTRB(
          metrics.contentHorizontalPadding,
          0,
          metrics.contentHorizontalPadding,
          metrics.contentBottomPadding,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeading(label: strings.text('Summary')),
            item(
              label: strings.text('Total play time'),
              value: strings.durationCompact(stats.totalPlayTime),
              showRule: true,
            ),
            item(
              label: strings.text('Games played'),
              value: '${stats.playedGamesCount}',
              showRule: false,
            ),
            if (stats.topGames.isNotEmpty) ...[
              SectionHeading(label: strings.text('Most played')),
              for (var i = 0; i < stats.topGames.length; i++)
                item(
                  label: stats.topGames[i].title,
                  value: strings.durationCompact(stats.topGames[i].playTime),
                  showRule: i < stats.topGames.length - 1,
                ),
            ],
            if (stats.recentLaunches.isNotEmpty) ...[
              SectionHeading(label: strings.text('Recently launched')),
              for (var i = 0; i < stats.recentLaunches.length; i++)
                item(
                  label: stats.recentLaunches[i].title,
                  value: switch (stats.recentLaunches[i].lastPlayedAt) {
                    final at? => strings.ago(at, now),
                    null => strings.durationCompact(
                      stats.recentLaunches[i].playTime,
                    ),
                  },
                  showRule: i < stats.recentLaunches.length - 1,
                ),
            ],
          ],
        ),
      ),
    );
  }
}
