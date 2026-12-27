// One service of the system health, as Settings › System draws it: its name,
// what it answers, and its state at the end.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/diagnostics/models/health_check.dart';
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
