// Settings › System › System health sub-page: every backend check in one card,
// walked line by line.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_system_core/launcher_system_core.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/features/diagnostics/models/module_status.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/health_service_line.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class HealthPage extends ConsumerStatefulWidget {
  const HealthPage({
    super.key,
    this.parentTitle,
    this.selectedIndex,
    this.fixedItems,
    this.fixedModules,
  });

  /// Parent category title shown in the breadcrumb (defaults to `System`).
  final String? parentTitle;

  /// Optional focused row index driven by Settings navigation.
  final int? selectedIndex;

  /// Frozen health items for previews and tests.
  final List<HealthCheckItem>? fixedItems;

  /// Frozen module availability items for previews and tests.
  final List<ModuleStatus>? fixedModules;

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
    final List<ModuleStatus> modules =
        widget.fixedModules ??
        (widget.fixedItems != null
            ? const []
            : ref.watch(moduleStatusesProvider).value ?? const []);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: metrics.listHeadingPadding,
          child: SettingsColumn(
            child: SettingsBreadcrumb(
              parent: widget.parentTitle ?? strings.text('System'),
              title: strings.text('System health'),
            ),
          ),
        ),
        Expanded(
          child: switch (asyncChecks) {
            AsyncLoading() => Center(
              child: EmptyState(
                icon: LucideIcons.activity,
                title: strings.text('Checking system…'),
                message: strings.text(
                  'Inspecting active services and hardware backends.',
                ),
              ),
            ),
            AsyncError(:final error) => Center(
              child: EmptyState(
                icon: LucideIcons.circleAlert,
                title: strings.text('Health check failed'),
                message: '$error',
              ),
            ),
            AsyncData(:final value) when value.isEmpty => Center(
              child: EmptyState(
                icon: LucideIcons.activity,
                title: strings.text('Unavailable'),
                message: strings.text(
                  'System health checks are not available on this platform.',
                ),
              ),
            ),
            AsyncData(:final value) => _buildList(value, modules),
          },
        ),
      ],
    );
  }

  Widget _buildList(List<HealthCheckItem> items, List<ModuleStatus> modules) {
    if (_rowKeys.length != items.length) {
      _rowKeys = List<GlobalKey>.generate(items.length, (_) => GlobalKey());
    }
    final style = context.style;
    final strings = context.launcher.strings;
    return LauncherScrollbar(
      controller: _scrollController,
      child: SingleChildScrollView(
        controller: _scrollController,
        padding: style.settings.listPadding,
        child: SettingsColumn(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                margin: style.surfaces.consoleSectionInset,
                decoration: style.connections.tableCard(focused: false),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, item) in items.indexed)
                      KeyedSubtree(
                        key: _rowKeys[index],
                        child: Touchable(
                          target: TouchItem(TouchArea.settingsRow, index),
                          child: GroupedLine(
                            padding: style.connections.tableLinePadding,
                            first: index == 0,
                            last: index == items.length - 1,
                            focused: widget.selectedIndex == index,
                            child: HealthServiceLine(item),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (modules.isNotEmpty) ...[
                SizedBox(height: style.surfaces.consoleSectionGap),
                Padding(
                  padding: style.surfaces.consoleSectionInset,
                  child: ConsoleSectionLabel(
                    strings.text('Modules & capabilities'),
                  ),
                ),
                SizedBox(height: style.surfaces.consoleRowGap),
                Container(
                  margin: style.surfaces.consoleSectionInset,
                  decoration: style.connections.tableCard(focused: false),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (index, module) in modules.indexed)
                        GroupedLine(
                          padding: style.connections.tableLinePadding,
                          first: index == 0,
                          last: index == modules.length - 1,
                          child: _ModuleStatusLine(module, strings),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ModuleStatusLine extends StatelessWidget {
  const _ModuleStatusLine(this.module, this.strings);

  final ModuleStatus module;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final style = context.style.connections;
    final colors = context.style.colors;
    final (label, tone) = switch (module.availability) {
      ModuleAvailable() => (strings.text('Available'), style.serviceUp),
      ModuleUnavailable(:final reason) => (
        switch (reason) {
          MissingBinary(:final binary) => strings.missingProgram(binary),
          MissingDbusService(:final service) => strings.serviceUnavailable(
            service,
          ),
          UnsupportedHardware(:final detail) => detail,
          UnsupportedPlatform() => strings.text('Unavailable'),
          PermissionDenied(:final detail) => detail,
        },
        colors.muted,
      ),
    };
    return Row(
      children: [
        Expanded(
          child: Text(
            module.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.tableValue,
          ),
        ),
        SizedBox(width: style.tableGap),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style.serviceState.copyWith(color: tone),
          ),
        ),
      ],
    );
  }
}
