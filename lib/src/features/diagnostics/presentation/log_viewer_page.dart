// Settings › System › Logs sub-page: controller-first scrollable viewer for
// recent launcher logs with level & domain filter chips.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_viewer_provider.dart';
import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class LogViewerPage extends ConsumerStatefulWidget {
  const LogViewerPage({super.key, this.parentTitle, this.fixedState});

  /// Parent category title shown in the breadcrumb (defaults to `System`).
  final String? parentTitle;

  /// Frozen state for previews and widget tests.
  final LogViewerState? fixedState;

  @override
  ConsumerState<LogViewerPage> createState() => _LogViewerPageState();
}

class _LogViewerPageState extends ConsumerState<LogViewerPage> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _itemKeys = {};

  @override
  void initState() {
    super.initState();
    if (widget.fixedState == null) {
      ref.listenManual(
        logViewerProvider.select(
          (s) => (s.selectedIndex, s.levelFilter, s.domainFilter),
        ),
        (previous, next) {
          if (previous != null && previous != next) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _follow(true));
          }
        },
      );
    }
  }

  void _follow(bool animate) {
    if (!mounted || !_scrollController.hasClients) return;
    final LogViewerState state =
        widget.fixedState ?? ref.read(logViewerProvider);
    final count = state.filteredEntries.length;
    if (count == 0) return;
    final index = state.selectedIndex.clamp(0, count - 1);
    final motion = animate
        ? context.motion
        : const LauncherMotion(enabled: false);
    if (index == 0) {
      _scrollController.scrollTo(0, motion: motion);
      return;
    }
    final target = _itemKeys[index]?.currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        alignment: .35,
        duration: motion.medium,
        curve: motion.standard,
      );
      return;
    }
    final maxScroll = _scrollController.position.maxScrollExtent;
    if (maxScroll <= 0 || count <= 1) return;
    final targetOffset = (maxScroll * (index / (count - 1))).clamp(
      0.0,
      maxScroll,
    );
    _scrollController.scrollTo(targetOffset, motion: motion);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    final strings = context.launcher.strings;
    final LogViewerState state =
        widget.fixedState ?? ref.watch(logViewerProvider);
    final filtered = state.filteredEntries;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: metrics.listHeadingPadding,
          child: PageBreadcrumb(
            parent: widget.parentTitle ?? strings.text('System'),
            current: strings.text('Logs'),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: metrics.contentHorizontalPadding,
          ),
          child: _FilterBar(
            state: state,
            filteredCount: filtered.length,
            strings: strings,
          ),
        ),
        SizedBox(height: metrics.rowBottomMargin),
        Expanded(
          child: switch (state.load) {
            LogLoadLoading() => Center(
              child: EmptyState(
                icon: Icons.article_outlined,
                title: strings.text('Loading logs…'),
                message: strings.text('Reading recent launcher activity.'),
              ),
            ),
            LogLoadError(:final message) => Center(
              child: EmptyState(
                icon: Icons.error_outline_rounded,
                title: strings.text('Could not read logs'),
                message: message,
              ),
            ),
            LogLoadReady() when state.entries.isEmpty => Center(
              child: EmptyState(
                icon: Icons.article_outlined,
                title: strings.text('No log entries'),
                message: strings.text(
                  'Launcher logs will appear here once written.',
                ),
              ),
            ),
            LogLoadReady() when filtered.isEmpty => Center(
              child: EmptyState(
                icon: Icons.filter_list_off_rounded,
                title: strings.text('No matching log entries'),
                message: strings.text(
                  'Change the level or domain filter to see more entries.',
                ),
              ),
            ),
            LogLoadReady() => Scrollbar(
              controller: _scrollController,
              child: ListView.builder(
                controller: _scrollController,
                padding: metrics.listPadding,
                itemCount: filtered.length,
                itemBuilder: (context, index) {
                  final key = _itemKeys.putIfAbsent(index, GlobalKey.new);
                  return _LogEntryRow(
                    key: key,
                    entry: filtered[index],
                    selected: index == state.selectedIndex,
                    showRule: index < filtered.length - 1,
                    onTap: widget.fixedState == null
                        ? () => ref
                              .read(logViewerProvider.notifier)
                              .selectIndex(index)
                        : null,
                  );
                },
              ),
            ),
          },
        ),
      ],
    );
  }
}

class _FilterBar extends StatelessWidget {
  const _FilterBar({
    required this.state,
    required this.filteredCount,
    required this.strings,
  });

  final LogViewerState state;
  final int filteredCount;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    final levelText = strings.labelled(
      'Level',
      strings.text(_levelFilterLabel(state.levelFilter)),
    );
    final domainText = strings.labelled(
      'Domain',
      state.domainFilter ?? strings.text('All'),
    );
    return Container(
      padding: metrics.rowPadding,
      decoration: style.surfaces.quickPipelineBar,
      child: Row(
        children: [
          StatusChip(
            label: levelText,
            muted: state.levelFilter == LogLevelFilter.all,
          ),
          SizedBox(width: metrics.rowActionGap),
          StatusChip(label: domainText, muted: state.domainFilter == null),
          const Spacer(),
          Text(
            '$filteredCount / ${state.entries.length}',
            style: style.text.captionMono,
          ),
        ],
      ),
    );
  }

  static String _levelFilterLabel(LogLevelFilter filter) => switch (filter) {
    LogLevelFilter.all => 'All',
    LogLevelFilter.debug => 'Debug',
    LogLevelFilter.info => 'Info',
    LogLevelFilter.warning => 'Warning',
    LogLevelFilter.error => 'Error',
  };
}

class _LogEntryRow extends StatelessWidget {
  const _LogEntryRow({
    super.key,
    required this.entry,
    required this.selected,
    required this.showRule,
    this.onTap,
  });

  final LogEntry entry;
  final bool selected;
  final bool showRule;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    final colors = style.colors;
    final (levelLabel, levelColor) = switch (entry.level) {
      LogLevel.debug => ('DEBUG', colors.muted),
      LogLevel.info => ('INFO', colors.accent),
      LogLevel.warning => ('WARN', colors.dangerSoft),
      LogLevel.error => ('ERROR', colors.danger),
    };
    final detail = entry.detail;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        decoration: showRule ? style.surfaces.rowRule : null,
        padding: metrics.rowMargin,
        child: FocusFrame(
          active: selected,
          radius: style.radii.row,
          child: AnimatedContainer(
            duration: context.motion.fast,
            padding: metrics.rowPadding,
            decoration: style.surfaces.listRow(focused: selected),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(entry.timeLabel, style: style.text.captionMono),
                    SizedBox(width: metrics.rowActionGap),
                    Text(
                      levelLabel,
                      style: style.text.chipLabel.copyWith(color: levelColor),
                    ),
                    SizedBox(width: metrics.rowActionGap),
                    Flexible(
                      child: Text(
                        '[${entry.domain}]',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.captionMono.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
                SizedBox(height: metrics.rowBottomMargin),
                Text(
                  entry.message,
                  maxLines: selected ? 6 : 2,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.body,
                ),
                if (detail != null && selected) ...[
                  SizedBox(height: metrics.rowBottomMargin),
                  Container(
                    width: double.infinity,
                    padding: metrics.rowPadding,
                    decoration: style.surfaces.perfCard,
                    child: Text(
                      detail,
                      maxLines: 12,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.captionMono,
                    ),
                  ),
                ] else if (detail != null) ...[
                  SizedBox(height: metrics.rowBottomMargin),
                  Text(
                    detail.split('\n').first,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.captionMono,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
