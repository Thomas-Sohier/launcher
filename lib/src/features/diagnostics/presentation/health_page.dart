// Settings › System › System health sub-page: displays asynchronous backend
// health checks using launcher_ui rows and status badges.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class HealthPage extends ConsumerStatefulWidget {
  const HealthPage({
    super.key,
    this.parentTitle,
    this.selectedIndex,
    this.fixedItems,
  });

  /// Parent category title shown in the breadcrumb (defaults to `System`).
  final String? parentTitle;

  /// Optional focused row index driven by Settings navigation.
  final int? selectedIndex;

  /// Frozen health items for previews and tests.
  final List<HealthCheckItem>? fixedItems;

  @override
  ConsumerState<HealthPage> createState() => _HealthPageState();
}

class _HealthPageState extends ConsumerState<HealthPage> {
  final ScrollController _scrollController = ScrollController();
  List<GlobalKey> _rowKeys = const [];

  @override
  void didUpdateWidget(covariant HealthPage oldWidget) {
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
    final AsyncValue<List<HealthCheckItem>> asyncChecks =
        widget.fixedItems != null
        ? AsyncData(widget.fixedItems!)
        : ref.watch(systemHealthProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: metrics.listHeadingPadding,
          child: PageBreadcrumb(
            parent: widget.parentTitle ?? strings.text('System'),
            current: strings.text('System health'),
          ),
        ),
        Expanded(
          child: switch (asyncChecks) {
            AsyncLoading() => Center(
              child: EmptyState(
                icon: Icons.monitor_heart_outlined,
                title: strings.text('Checking system…'),
                message: strings.text(
                  'Inspecting active services and hardware backends.',
                ),
              ),
            ),
            AsyncError(:final error) => Center(
              child: EmptyState(
                icon: Icons.error_outline_rounded,
                title: strings.text('Health check failed'),
                message: '$error',
              ),
            ),
            AsyncData(:final value) when value.isEmpty => Center(
              child: EmptyState(
                icon: Icons.monitor_heart_outlined,
                title: strings.text('Unavailable'),
                message: strings.text(
                  'System health checks are not available on this platform.',
                ),
              ),
            ),
            AsyncData(:final value) => _buildList(value, strings),
          },
        ),
      ],
    );
  }

  Widget _buildList(List<HealthCheckItem> items, AppStrings strings) {
    if (_rowKeys.length != items.length) {
      _rowKeys = List<GlobalKey>.generate(items.length, (_) => GlobalKey());
    }
    return Scrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: context.style.settings.listPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < items.length; i++)
              KeyedSubtree(
                key: _rowKeys[i],
                child: _HealthRow(
                  item: items[i],
                  selected: widget.selectedIndex == i,
                  showRule: i < items.length - 1,
                  strings: strings,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HealthRow extends StatelessWidget {
  const _HealthRow({
    required this.item,
    required this.selected,
    required this.showRule,
    required this.strings,
  });

  final HealthCheckItem item;
  final bool selected;
  final bool showRule;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final detail = item.detail;
    return SettingRow(
      label: strings.text(item.labelKey),
      description: detail == null ? null : strings.text(detail),
      selected: selected,
      showRule: showRule,
      value: _HealthStatusBadge(status: item.status, strings: strings),
    );
  }
}

class _HealthStatusBadge extends StatelessWidget {
  const _HealthStatusBadge({required this.status, required this.strings});

  final HealthStatus status;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final metrics = style.settings;

    return switch (status) {
      HealthStatus.ok => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.check_circle_rounded,
            size: metrics.valueChevronSize,
            color: colors.success,
          ),
          SizedBox(width: metrics.rowActionGap),
          StatusChip(label: strings.text('OK')),
        ],
      ),
      HealthStatus.warning => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: metrics.valueChevronSize,
            color: colors.dangerSoft,
          ),
          SizedBox(width: metrics.rowActionGap),
          Container(
            padding: style.modal.chipPadding,
            decoration: style.surfaces.quickWarningCard,
            child: Text(
              strings.text('Warning'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.chipLabel.copyWith(color: colors.dangerSoft),
            ),
          ),
        ],
      ),
      HealthStatus.unavailable => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.remove_circle_outline_rounded,
            size: metrics.valueChevronSize,
            color: colors.muted,
          ),
          SizedBox(width: metrics.rowActionGap),
          StatusChip(label: strings.text('Unavailable'), muted: true),
        ],
      ),
      HealthStatus.error => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.error_rounded,
            size: metrics.valueChevronSize,
            color: colors.danger,
          ),
          SizedBox(width: metrics.rowActionGap),
          Container(
            padding: style.modal.chipPadding,
            decoration: style.surfaces.quickWarningCard,
            child: Text(
              strings.text('Error'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.chipLabel.copyWith(color: colors.danger),
            ),
          ),
        ],
      ),
    };
  }
}
