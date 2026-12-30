// Settings › System: language and updates, machine details, health of the
// services, troubleshooting. Plain rows of the schema but for its two cards.

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_hardware/launcher_hardware.dart' as hw;
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/features/diagnostics/presentation/health_service_line.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/features/settings/presentation/connection_widgets.dart';
import 'package:switch_launcher/src/features/settings/presentation/grouped_list.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_rows.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/diagnostics_providers.dart';
import 'package:switch_launcher/src/providers/system_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class SystemHubSection extends StatelessWidget {
  const SystemHubSection({super.key});

  @override
  Widget build(BuildContext context) => SettingsRows(
    builders: {
      SettingsRowId.softwareUpdate: (context, row) => ConsoleActionRow(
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
      SettingsRowId.systemInformation: (_, row) => _MachineCard(row),
      SettingsRowId.storage: (_, row) => _StorageCard(focused: row.focused),
      SettingsRowId.systemHealth: (_, row) => _HealthCard(focused: row.focused),
      SettingsRowId.resetSettings: (_, row) => ConsoleActionRow(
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
            SettingsRow.of(
              def,
              builder: (_, row) => ReadingLine(
                label: row.label,
                value: row.value,
                figure: def.figure,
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
              figure: def.figure,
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
              GroupedLine(
                padding: style.tableLinePadding,
                first: index == 0,
                last: index == value.length - 1,
                child: HealthServiceLine(check),
              ),
          ],
        ),
      },
    );
  }
}

class _StorageCard extends ConsumerWidget {
  const _StorageCard({required this.focused});

  final bool focused;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (SettingsRowsScope.of(context).preview != null) {
      return const SizedBox.shrink();
    }
    final volumes = ref.watch(storageVolumesProvider).value ?? const [];
    if (volumes.isEmpty) return const SizedBox.shrink();
    final style = context.style.connections;
    final strings = context.launcher.strings;
    return DecoratedBox(
      decoration: style.tableCard(focused: focused),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, volume) in volumes.indexed)
            GroupedLine(
              padding: style.tableLinePadding,
              first: index == 0,
              last: index == volumes.length - 1,
              child: _StorageVolumeLine(
                volume: volume,
                style: style,
                strings: strings,
              ),
            ),
        ],
      ),
    );
  }
}

class _StorageVolumeLine extends StatelessWidget {
  const _StorageVolumeLine({
    required this.volume,
    required this.style,
    required this.strings,
  });

  final hw.StorageVolume volume;
  final ConnectionsStyle style;
  final AppStrings strings;

  @override
  Widget build(BuildContext context) {
    final title = volume.label == 'Internal'
        ? strings.text('Internal')
        : volume.label;
    final kindLabel = strings.text(switch (volume.kind) {
      hw.StorageVolumeKind.internal => 'Internal',
      hw.StorageVolumeKind.sdCard => 'SD card',
      hw.StorageVolumeKind.usb => 'USB drive',
      hw.StorageVolumeKind.other => 'Other',
    });
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.tableValue,
              ),
              if (kindLabel != title)
                Text(
                  kindLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.serviceDetail,
                ),
            ],
          ),
        ),
        SizedBox(width: style.tableGap),
        if (volume.totalBytes > 0)
          Text(
            strings.diskFree(volume.freeBytes, volume.totalBytes),
            style: style.serviceState,
          ),
      ],
    );
  }
}
