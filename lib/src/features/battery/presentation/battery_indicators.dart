// Battery indicators, shared by the home status bar and the side panels.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/battery/models/battery_status.dart';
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
    this.textStyle,
  });

  final BatteryStatus status;
  final double size;

  /// Text next to the icon; the bare percentage when null.
  final String? label;
  final String? semanticsLabel;

  /// Role of the text; the status bar's when null.
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    final colors = context.style.colors;
    final strings = context.launcher.strings;
    final color = status.low ? colors.danger : colors.onSurface;
    final level = (status.percent * 7 / 100).round().clamp(0, 6);
    final icon = status.charge == BatteryCharge.full
        ? Icons.battery_full
        : const [
            Icons.battery_0_bar,
            Icons.battery_1_bar,
            Icons.battery_2_bar,
            Icons.battery_3_bar,
            Icons.battery_4_bar,
            Icons.battery_5_bar,
            Icons.battery_6_bar,
          ][level];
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
            Icon(Icons.bolt, size: size, color: colors.onSurface),
          Icon(icon, size: size * 1.3, color: color),
          Text(
            label ?? '${status.percent}%',
            style: (textStyle ?? context.style.home.status).copyWith(
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// All the controllers' batteries, separated by a gap.
class ControllerBatteriesRow extends StatelessWidget {
  const ControllerBatteriesRow({
    super.key,
    required this.batteries,
    required this.size,
  });

  final List<ControllerBattery> batteries;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final (i, battery) in batteries.indexed) ...[
        if (i > 0) SizedBox(width: size * .6),
        _ControllerBatteryIndicator(battery: battery, size: size),
      ],
    ],
  );
}

final _leftSidePattern = RegExp(
  r'(?:^|[^a-z0-9])(?:left|l)(?:[^a-z0-9]|$)',
  caseSensitive: false,
);
final _rightSidePattern = RegExp(
  r'(?:^|[^a-z0-9])(?:right|r)(?:[^a-z0-9]|$)',
  caseSensitive: false,
);

/// Detects a detachable controller side label (`'L'` or `'R'`) from [name],
/// or returns `null` when neither side token is present.
String? controllerBatterySide(String name) {
  final hasLeft = _leftSidePattern.hasMatch(name);
  final hasRight = _rightSidePattern.hasMatch(name);
  if (hasLeft == hasRight) return null;
  return hasLeft ? 'L' : 'R';
}

/// One wireless controller: a gamepad glyph and its battery.
class _ControllerBatteryIndicator extends StatelessWidget {
  const _ControllerBatteryIndicator({
    required this.battery,
    required this.size,
  });

  final ControllerBattery battery;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final strings = context.launcher.strings;
    final percent = battery.percent;
    final side = controllerBatterySide(battery.name);
    return Semantics(
      label: [
        battery.name,
        if (percent != null) '$percent %',
        if (battery.charging) strings.text('Charging'),
      ].join(', '),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.sports_esports_rounded,
            size: size * .95,
            color: colors.onSurface,
          ),
          if (side != null) ...[
            SizedBox(width: size * .12),
            Text(side, style: style.text.caption.copyWith(color: colors.muted)),
          ],
          SizedBox(width: size * .2),
          ControllerBatteryGlyph(battery: battery, size: size),
        ],
      ),
    );
  }
}
