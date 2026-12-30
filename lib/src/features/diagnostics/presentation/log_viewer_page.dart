// Settings › System › Logs sub-page: controller-first scrollable viewer for
// recent launcher logs with level & domain filter chips.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart' show NavKey;
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/diagnostics/application/log_viewer_provider.dart';
import 'package:switch_launcher/src/features/diagnostics/models/log_entry.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/navigation/focus_scroll_tracker.dart';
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
  final FocusScrollTracker _scroll = FocusScrollTracker();
  LogLoadState? _cachedLoad;
  LogLevelFilter? _cachedLevelFilter;
  String? _cachedDomainFilter;
  List<LogEntry>? _cachedFiltered;

  @override
  void initState() {
    super.initState();
    final initialIndex =
        widget.fixedState?.selectedIndex ??
        ref.read(logViewerProvider).selectedIndex;
    if (initialIndex > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(false));
    }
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

  @override
  void didUpdateWidget(covariant LogViewerPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final fixed = widget.fixedState;
    final oldFixed = oldWidget.fixedState;
    if (fixed != null &&
        oldFixed != null &&
        (fixed.selectedIndex != oldFixed.selectedIndex ||
            fixed.levelFilter != oldFixed.levelFilter ||
            fixed.domainFilter != oldFixed.domainFilter)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _follow(false));
    }
  }

  List<LogEntry> _filteredEntries(
    LogLoadState load,
    LogLevelFilter levelFilter,
    String? domainFilter,
  ) {
    if (_cachedLoad == load &&
        _cachedLevelFilter == levelFilter &&
        _cachedDomainFilter == domainFilter &&
        _cachedFiltered != null) {
      return _cachedFiltered!;
    }
    final filtersChanged =
        _cachedLevelFilter != levelFilter ||
        _cachedDomainFilter != domainFilter;
    final entries = switch (load) {
      LogLoadReady(:final entries) => entries,
      LogLoadLoading() || LogLoadError() => const <LogEntry>[],
    };
    final filtered = List<LogEntry>.unmodifiable([
      for (final entry in entries)
        if (levelFilter.matches(entry.level) &&
            (domainFilter == null || entry.domain == domainFilter))
          entry,
    ]);
    if (filtersChanged) {
      _scroll.resetKeys();
    } else {
      _scroll.pruneTo(filtered.length);
    }
    _cachedLoad = load;
    _cachedLevelFilter = levelFilter;
    _cachedDomainFilter = domainFilter;
    _cachedFiltered = filtered;
    return filtered;
  }

  void _follow(bool animate) {
    if (!mounted) return;
    final LogViewerState state =
        widget.fixedState ?? ref.read(logViewerProvider);
    final filtered = _filteredEntries(
      state.load,
      state.levelFilter,
      state.domainFilter,
    );
    if (filtered.isEmpty) return;
    _scroll.scrollTo(
      state.selectedIndex.clamp(0, filtered.length - 1),
      context: context,
      animate: animate,
      fallbackItemCount: filtered.length,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    final strings = context.launcher.strings;
    final fixed = widget.fixedState;
    final (load, levelFilter, domainFilter) = fixed != null
        ? (fixed.load, fixed.levelFilter, fixed.domainFilter)
        : ref.watch(
            logViewerProvider.select(
              (s) => (s.load, s.levelFilter, s.domainFilter),
            ),
          );
    final totalEntries = switch (load) {
      LogLoadReady(:final entries) => entries,
      LogLoadLoading() || LogLoadError() => const <LogEntry>[],
    };
    final filtered = _filteredEntries(load, levelFilter, domainFilter);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: metrics.listHeadingPadding,
          child: SettingsBreadcrumb(
            parent: widget.parentTitle ?? strings.text('System'),
            title: strings.text('Logs'),
          ),
        ),
        SizedBox(height: style.surfaces.consoleSectionGap),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: metrics.contentHorizontalPadding,
          ),
          child: _FilterBar(
            levelFilter: levelFilter,
            domainFilter: domainFilter,
            filteredCount: filtered.length,
            totalCount: totalEntries.length,
            strings: strings,
          ),
        ),
        SizedBox(height: metrics.rowBottomMargin),
        Expanded(
          child: switch (load) {
            LogLoadLoading() => Center(
              child: EmptyState(
                icon: LucideIcons.fileText,
                title: strings.text('Loading logs…'),
                message: strings.text('Reading recent launcher activity.'),
              ),
            ),
            LogLoadError(:final message) => Center(
              child: EmptyState(
                icon: LucideIcons.circleAlert,
                title: strings.text('Could not read logs'),
                message: message,
              ),
            ),
            LogLoadReady() when totalEntries.isEmpty => Center(
              child: EmptyState(
                icon: LucideIcons.fileText,
                title: strings.text('No log entries'),
                message: strings.text(
                  'Launcher logs will appear here once written.',
                ),
              ),
            ),
            LogLoadReady() when filtered.isEmpty => Center(
              child: EmptyState(
                icon: LucideIcons.funnelX,
                title: strings.text('No matching log entries'),
                message: strings.text(
                  'Change the level or domain filter to see more entries.',
                ),
              ),
            ),
            LogLoadReady() => LauncherScrollbar(
              controller: _scroll.controller,
              child: ListView.builder(
                controller: _scroll.controller,
                padding: metrics.listPadding,
                itemCount: filtered.length,
                itemBuilder: (context, index) => _LogEntryRowHost(
                  key: _scroll.keyFor(index),
                  index: index,
                  entry: filtered[index],
                  fixedSelected: fixed == null
                      ? null
                      : index == fixed.selectedIndex,
                  showRule: index < filtered.length - 1,
                ),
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
    required this.levelFilter,
    required this.domainFilter,
    required this.filteredCount,
    required this.totalCount,
    required this.strings,
  });

  final LogLevelFilter levelFilter;
  final String? domainFilter;
  final int filteredCount;
  final int totalCount;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    final levelText = strings.labelled(
      'Level',
      strings.text(_levelFilterLabel(levelFilter)),
    );
    final domainText = strings.labelled(
      'Domain',
      domainFilter ?? strings.text('All'),
    );
    return Container(
      padding: metrics.rowPadding,
      decoration: style.surfaces.quickPipelineBar,
      child: Row(
        children: [
          Touchable(
            target: const TouchKey(NavKey.r),
            child: StatusChip(
              label: levelText,
              muted: levelFilter == LogLevelFilter.all,
            ),
          ),
          SizedBox(width: metrics.rowActionGap),
          Touchable(
            target: const TouchKey(NavKey.right),
            child: StatusChip(label: domainText, muted: domainFilter == null),
          ),
          const Spacer(),
          Text('$filteredCount / $totalCount', style: style.text.captionMono),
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

class _LogEntryRowHost extends ConsumerWidget {
  const _LogEntryRowHost({
    super.key,
    required this.index,
    required this.entry,
    required this.fixedSelected,
    required this.showRule,
  });

  final int index;
  final LogEntry entry;
  final bool? fixedSelected;
  final bool showRule;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bool selected = switch (fixedSelected) {
      final value? => value,
      null => ref.watch(
        logViewerProvider.select((s) => s.selectedIndex == index),
      ),
    };
    return Touchable(
      target: TouchItem(TouchArea.settingsRow, index),
      child: _LogEntryRow(entry: entry, selected: selected, showRule: showRule),
    );
  }
}

class _LogEntryRow extends StatelessWidget {
  const _LogEntryRow({
    required this.entry,
    required this.selected,
    required this.showRule,
  });

  final LogEntry entry;
  final bool selected;
  final bool showRule;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final metrics = style.settings;
    final colors = style.colors;
    final (levelLabel, levelColor) = switch (entry.level) {
      LogLevel.debug => ('DEBUG', colors.muted),
      LogLevel.info => ('INFO', colors.accent),
      LogLevel.warning => ('WARN', colors.warning),
      LogLevel.error => ('ERROR', colors.danger),
    };
    final detail = entry.detail;

    return Container(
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
    );
  }
}
