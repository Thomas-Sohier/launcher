// The bars around the Settings pages: title and readings of the machine at the
// top, a remark and the controller hints at the foot.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/presentation/battery_icon.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/status_bar.dart'
    show NetworkStatusIcon;
import 'package:switch_launcher/src/features/settings/application/settings_hints.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';
import 'package:switch_launcher/src/providers/battery_providers.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/network_providers.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/time/clock_provider.dart';
import 'package:switch_launcher/src/shared/widgets/minute_ticker.dart';

/// The centred column a page is laid out in (672 px of the mock-ups).
class SettingsColumn extends StatelessWidget {
  const SettingsColumn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: context.style.settings.contentMaxWidth,
      ),
      child: child,
    ),
  );
}

class SettingsTopBar extends StatelessWidget {
  const SettingsTopBar({
    super.key,
    required this.title,
    this.icon = LucideIcons.settings,
    this.fixedStatus,
  });

  final String title;
  final IconData icon;

  /// Readings frozen for previews; null follows the machine.
  final SettingsBarStatus? fixedStatus;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    return Container(
      height: settings.headerHeight,
      padding: settings.headerPadding,
      decoration: style.surfaces.headerBar,
      child: Row(
        children: [
          Icon(icon, size: settings.headerIconSize, color: style.colors.accent),
          SizedBox(width: settings.headerGap),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleTopBarTitle,
            ),
          ),
          if (fixedStatus case final status?)
            _BarReadings(status: status)
          else
            const _LiveBarReadings(),
        ],
      ),
    );
  }
}

class _LiveBarReadings extends ConsumerWidget {
  const _LiveBarReadings();

  @override
  Widget build(BuildContext context, WidgetRef ref) => _BarReadings(
    status: SettingsBarStatus(
      tunnel: ref.watch(
        wireGuardProvider.select(
          (state) => state.tunnels.where((t) => t.isUp).firstOrNull?.name,
        ),
      ),
      network: ref.watch(networkStatusProvider),
      battery: ref.watch(batteryStatusProvider),
      clockFormat: ref.watch(
        settingsProvider.select((s) => s.statusBar.clockFormat),
      ),
      now: ref.watch(clockProvider),
    ),
  );
}

class _BarReadings extends StatelessWidget {
  const _BarReadings({required this.status});

  final SettingsBarStatus status;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    final colors = style.colors;
    final figure = style.text.consoleBarFigure;
    final gap = SizedBox(width: settings.statusGap);
    final inner = SizedBox(width: settings.statusInnerGap);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (status.tunnel case final tunnel?) ...[
          Icon(
            LucideIcons.shieldCheck,
            size: settings.statusIconSize,
            color: colors.accent,
          ),
          inner,
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: settings.sidebarWidth),
            child: Text(
              tunnel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: figure.copyWith(color: colors.accent),
            ),
          ),
          gap,
        ],
        NetworkStatusIcon(
          status: status.network,
          size: settings.statusIconSize,
        ),
        gap,
        if (status.battery case final battery?) ...[
          if (battery.charging)
            Icon(
              LucideIcons.zap,
              size: settings.statusIconSize,
              color: colors.healthySoft,
            ),
          Icon(
            batteryIcon(battery),
            size: settings.statusBatterySize,
            color: battery.low ? colors.danger : colors.healthySoft,
          ),
          inner,
          Text('${battery.percent} %', style: figure),
          gap,
        ],
        MinuteTicker(
          now: status.now,
          builder: (time) => Text(
            formatClock(time, status.clockFormat),
            style: figure.copyWith(color: colors.onSurface),
          ),
        ),
      ],
    );
  }
}

class SettingsFooterBar extends StatelessWidget {
  const SettingsFooterBar({
    super.key,
    required this.hints,
    this.note = 'Changes apply live to the home screen and the quick menu',
  });

  final List<SettingsHint> hints;

  /// Remark at the left (an AppStrings key); null hides it on read-only pages.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    final note = this.note;
    return Container(
      height: settings.footerHeight,
      padding: EdgeInsets.symmetric(
        horizontal: settings.footerHorizontalPadding,
      ),
      decoration: style.surfaces.footerBar,
      child: Row(
        children: [
          if (note != null && note.isNotEmpty)
            Expanded(
              child: Text(
                context.launcher.strings.text(note),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleFooterNote,
              ),
            )
          else
            const Spacer(),
          for (final hint in hints) ...[
            SizedBox(width: settings.footerHintGap),
            Padding(
              padding: EdgeInsets.only(right: style.space.sm),
              child: ControllerHint(button: hint.button, label: hint.label),
            ),
          ],
        ],
      ),
    );
  }
}
