// Settings › System: language and updates, machine details, health of the
// services, troubleshooting. Plain rows of the schema but for its two cards.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/connection_widgets.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class SystemHubSection extends StatelessWidget {
  const SystemHubSection({super.key});

  @override
  Widget build(BuildContext context) => SettingsRows(
    builders: {
      'Software update': (context, row) => ConsoleActionRow(
        icon: row.def.icon,
        label: row.label,
        description: row.description,
        // Nothing was asked yet: the label already says what A does.
        trailingText:
            row.value == context.launcher.strings.text('Check for updates')
            ? null
            : row.value,
        focused: row.focused,
      ),
      'System information': (_, row) => _MachineCard(row),
      'System health': (_, row) => _HealthCard(focused: row.focused),
      'Reset launcher settings': (_, row) => ConsoleActionRow(
        icon: row.def.icon,
        label: row.label,
        description: row.description,
        destructive: true,
        focused: row.focused,
      ),
    },
  );
}

/// Settings › System › System information: the same table, walked line by
/// line.
class SystemInfoSubMenuSection extends StatelessWidget {
  const SystemInfoSubMenuSection({super.key});

  @override
  Widget build(BuildContext context) {
    final rows = SettingsRowsScope.of(context).rows;
    return DecoratedBox(
      decoration: context.style.connections.tableCard(focused: false),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, def) in rows.indexed)
            SettingsRow(
              def.label,
              builder: (_, row) => ReadingLine(
                label: row.label,
                value: row.value,
                figure: _isFigure(def),
                first: index == 0,
                last: index == rows.length - 1,
                focused: row.focused,
              ),
            ),
        ],
      ),
    );
  }
}

/// The names are texts; the rest is read digit by digit.
bool _isFigure(RowDef def) =>
    def.label != 'Machine' && def.label != 'Operating system';

@immutable
class _Values {
  const _Values(this.texts);

  final List<String> texts;

  @override
  bool operator ==(Object other) =>
      other is _Values && listEquals(other.texts, texts);

  @override
  int get hashCode => Object.hashAll(texts);
}

class _MachineCard extends ConsumerWidget {
  const _MachineCard(this.row);

  final SettingsRowState row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preview = SettingsRowsScope.of(context).preview;
    final strings = context.launcher.strings;
    final readings = row.def.subRows;
    final screenSize =
        MediaQuery.sizeOf(context) * MediaQuery.devicePixelRatioOf(context);
    _Values read(SettingsView view) => _Values([
      for (final def in readings)
        def.value?.call(view, row.settings, strings) ?? '',
    ]);
    final values = preview != null
        ? read(preview.view)
        : ref.watch(
            settingsViewProvider.select(
              (v) => read(v.withScreenSize(screenSize)),
            ),
          );
    return DecoratedBox(
      decoration: context.style.connections.tableCard(focused: row.focused),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, def) in readings.indexed)
            ReadingLine(
              label: strings.text(def.displayLabel),
              value: values.texts[index],
              figure: _isFigure(def),
              first: index == 0,
              last: index == readings.length - 1,
            ),
        ],
      ),
    );
  }
}

/// What the services answer; A opens the whole report.
class _HealthCard extends ConsumerWidget {
  const _HealthCard({required this.focused});

  final bool focused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = context.style.connections;
    final strings = context.launcher.strings;
    final preview = SettingsRowsScope.of(context).preview;
    final AsyncValue<List<HealthCheckItem>> checks = preview != null
        ? AsyncData(preview.health ?? const [])
        : ref.watch(systemHealthProvider);
    Widget message(String key) => Padding(
      padding: style.linePadding,
      child: Text(strings.text(key), style: style.tableLabel),
    );
    return DecoratedBox(
      decoration: style.tableCard(focused: focused),
      child: switch (checks) {
        AsyncLoading() => message('Checking system…'),
        AsyncError() => message('Health check failed'),
        AsyncData(:final value) when value.isEmpty => message(
          'System health checks are not available on this platform.',
        ),
        AsyncData(:final value) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, check) in value.indexed)
              CardLine(
                padding: style.tableLinePadding,
                first: index == 0,
                last: index == value.length - 1,
                child: _ServiceLine(check),
              ),
          ],
        ),
      },
    );
  }
}

class _ServiceLine extends StatelessWidget {
  const _ServiceLine(this.check);

  final HealthCheckItem check;

  @override
  Widget build(BuildContext context) {
    final style = context.style.connections;
    final colors = context.style.colors;
    final strings = context.launcher.strings;
    final (state, tone) = switch (check.status) {
      HealthStatus.ok => ('Active', style.serviceUp),
      HealthStatus.warning => ('Warning', colors.warning),
      HealthStatus.unavailable => ('Unavailable', colors.muted),
      HealthStatus.error => ('Error', colors.danger),
    };
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.text(check.labelKey),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.tableValue,
              ),
              if (check.detail case final detail?)
                Text(
                  strings.text(detail),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.serviceDetail,
                ),
            ],
          ),
        ),
        SizedBox(width: style.tableGap),
        Text(
          strings.text(state),
          style: style.serviceState.copyWith(color: tone),
        ),
      ],
    );
  }
}
