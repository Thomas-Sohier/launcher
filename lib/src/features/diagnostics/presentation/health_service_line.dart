// One service of the system health, as Settings › System draws it: its name,
// what it answers, and its state at the end. The only place that words the
// typed values of a health check.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class HealthServiceLine extends StatelessWidget {
  const HealthServiceLine(this.check, {super.key});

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
                _name(strings, check.service),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.tableValue,
              ),
              if (check.detail case final detail?)
                Text(
                  _detail(strings, detail),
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

  static String _name(AppStrings strings, HealthService service) =>
      switch (service) {
        HealthService.inputPlumber => 'InputPlumber',
        HealthService.compositor => strings.text('Compositor'),
        HealthService.networkManager => 'NetworkManager',
        HealthService.uPower => 'UPower',
        HealthService.umuRun => 'umu-run',
        HealthService.mako => 'MAKO',
        HealthService.memoryCgroup => strings.text('Memory cgroup'),
        HealthService.storage => strings.text('Storage'),
      };

  static String _detail(AppStrings strings, HealthDetail detail) =>
      switch (detail) {
        HealthNameDetail(:final name) => name,
        HealthFreeSpace(:final freeBytes, :final freePercent) =>
          strings.freeSpace(freeBytes, freePercent),
        HealthStateDetail(:final state) => switch (state) {
          HealthState.active => strings.text('Active'),
          HealthState.inactive => strings.text('Inactive'),
          HealthState.available => strings.text('Available'),
          HealthState.unavailable => strings.text('Unavailable'),
          HealthState.detected => strings.text('Detected'),
          HealthState.notDetected => strings.text('Not detected'),
          HealthState.notInstalled => strings.text('Not installed'),
          HealthState.enabled => strings.enabled(on: true),
          HealthState.disabled => strings.enabled(on: false),
        },
      };
}
