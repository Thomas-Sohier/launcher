// Battery indicators, shared by the home top bar and the side panels.
//
// The top bar draws them `quiet`: larger figures and one colour, where only the
// figure of a low battery turns red, and no bolt between the controllers'
// figures.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
import 'package:switch_launcher/src/features/battery/presentation/battery_icon.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controller_battery_glyph.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// The machine's battery: level icon, bolt when charging, red when low.
class OwnBatteryIndicator extends StatelessWidget {
  const OwnBatteryIndicator({
    super.key,
    required this.status,
    required this.size,
    this.label,
    this.semanticsLabel,
    this.quiet = false,
  });

  final BatteryStatus status;
  final double size;

  /// Text next to the icon; the bare percentage when null.
  final String? label;
  final String? semanticsLabel;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final colors = context.style.colors;
    final strings = context.launcher.strings;
    final home = context.style.home;
    final text = quiet
        ? home.barFigures
        : home.status.copyWith(color: colors.textSecondary);
    return Semantics(
      label:
          semanticsLabel ??
          [
            '${status.percent} %',
            if (status.charging) strings.text('Charging'),
          ].join(', '),
      excludeSemantics: semanticsLabel != null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (status.charging)
            Icon(
              LucideIcons.zap,
              size: home.chargeBoltSize(size),
              color: quiet ? colors.onSurface : colors.accent,
            ),
          Icon(
            batteryIcon(status),
            size: size,
            color: quiet
                ? colors.onSurface
                : status.low
                ? colors.danger
                : colors.batteryGlyph,
          ),
          SizedBox(width: home.statusInnerGap),
          Text(
            label ?? '${status.percent} %',
            style: status.low ? text.copyWith(color: colors.danger) : text,
          ),
        ],
      ),
    );
  }
}

/// All the controllers' batteries in one item: a gamepad, then `82/76 %`. A low
/// one is red, a charging one has a bolt, one that only knows a level shows its
/// battery glyph.
class ControllerBatteriesRow extends StatelessWidget {
  const ControllerBatteriesRow({
    super.key,
    required this.batteries,
    required this.size,
    this.quiet = false,
  });

  final List<ControllerBattery> batteries;
  final bool quiet;

  /// Side of the gamepad glyph.
  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.style.colors;
    final home = context.style.home;
    final strings = context.launcher.strings;
    final text = quiet ? home.barFigures : home.statusMuted;
    return Semantics(
      label: [
        for (final battery in batteries)
          [
            battery.name,
            if (battery.percent case final percent?) '$percent %',
            if (battery.charging) strings.text('Charging'),
          ].join(', '),
      ].join(' · '),
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            LucideIcons.gamepad2,
            size: size,
            color: quiet ? colors.onSurface : colors.textSecondary,
          ),
          SizedBox(width: home.statusInnerGap),
          for (final (i, battery) in batteries.indexed) ...[
            if (i > 0) Text('/', style: text),
            if (battery.percent case final percent?) ...[
              if (battery.charging && !quiet)
                Icon(
                  LucideIcons.zap,
                  size: home.chargeBoltSize(size),
                  color: colors.accent,
                ),
              Text(
                '$percent',
                style: battery.isLow && !battery.charging
                    ? text.copyWith(color: colors.danger)
                    : text,
              ),
            ] else
              ControllerBatteryGlyph(battery: battery, size: size),
          ],
          if (batteries.any((b) => b.percent != null)) Text(' %', style: text),
        ],
      ),
    );
  }
}
