// How a controller reads in one line: connection, profile and charge. Shared by
// the full screen page and the card of Settings.

import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/legion_go_battery_parser.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/i18n/strings.dart';

/// Connection, then the controller the games see or where it is plugged.
List<String> controllerFacts(ConnectedControllerItem item, AppStrings strings) {
  final device = item.device;
  final target = switch (device.virtualTarget) {
    'ds5' => 'DualSense',
    'xb360' => 'Xbox 360',
    final other => other,
  };
  return [
    if (device.origin == InputDeviceOrigin.builtin)
      strings.text('Built-in controller')
    else if (item.bluetooth != null)
      'Bluetooth'
    else
      strings.text(switch (device.status) {
        InputDeviceStatus.connected => 'Connected',
        InputDeviceStatus.disconnected => 'Disconnected',
        InputDeviceStatus.unavailable => 'Unavailable',
      }),
    if (target != null)
      target
    else if (device.origin != InputDeviceOrigin.builtin &&
        item.bluetooth == null)
      device.eventPath,
  ];
}

/// Percentage, or the level a driver without one reports; null when unknown.
String? chargeLabel(ControllerBattery battery, AppStrings strings) =>
    switch (battery.percent) {
      final percent? => '$percent %',
      null => switch (battery.level) {
        BatteryLevel.critical => strings.text('Critical'),
        BatteryLevel.low => strings.text('Low'),
        BatteryLevel.normal => strings.text('Normal'),
        BatteryLevel.high => strings.text('High'),
        BatteryLevel.full => strings.text('Full'),
        BatteryLevel.unknown => null,
      },
    };

/// The battery of [item] when it is one piece.
ControllerBattery? controllerBattery(
  ConnectedControllerItem item,
  Map<String, ControllerBattery> batteries,
) =>
    batteries[item.device.eventPath] ??
    switch (item.bluetooth?.batteryPercent) {
      final percent? => ControllerBattery(
        name: item.device.name,
        percent: percent,
      ),
      null => null,
    };

bool isLeftHalf(ControllerBattery battery) =>
    battery.name == legionGoLeftControllerName;

/// Facts one after the other, parted by a faint dot.
class FactsLine extends StatelessWidget {
  const FactsLine(this.facts, {super.key, this.first, this.figure});

  final List<String> facts;

  /// Colour of the first one, when it stands out.
  final Color? first;

  /// A measure after them.
  final String? figure;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final gap = SizedBox(width: style.controllers.metaGap);
    final text = style.text.consoleRowDescription;
    return Row(
      children: [
        for (final (index, fact) in facts.indexed) ...[
          if (index > 0) ...[
            gap,
            Text('·', style: text.copyWith(color: style.colors.textSubtle)),
            gap,
          ],
          Flexible(
            child: Text(
              fact,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: index == 0 && first != null
                  ? text.copyWith(color: first)
                  : text,
            ),
          ),
        ],
        if (figure case final figure?) ...[
          gap,
          Text('·', style: text.copyWith(color: style.colors.textSubtle)),
          gap,
          Text(figure, style: style.text.listCount),
        ],
      ],
    );
  }
}

/// Accent square with a gamepad.
class ControllerIconSquare extends StatelessWidget {
  const ControllerIconSquare({super.key, this.outlined = false});

  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final controllers = context.style.controllers;
    return Container(
      width: controllers.iconBox,
      height: controllers.iconBox,
      decoration: controllers.iconSquare(outlined: outlined),
      child: Icon(
        LucideIcons.gamepad2,
        size: controllers.iconSize,
        color: context.style.colors.accent,
      ),
    );
  }
}

/// A charge in figures, red when low, with a bolt while it charges.
class ChargeFigure extends StatelessWidget {
  const ChargeFigure(this.battery, {super.key, required this.label});

  final ControllerBattery battery;
  final String label;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final low = battery.isLow && !battery.charging;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (battery.charging) ...[
          Icon(
            LucideIcons.zap,
            size: style.surfaces.consoleSummaryIconSize,
            color: style.colors.healthySoft,
          ),
          SizedBox(width: style.surfaces.consoleSmallGap),
        ],
        Text(
          label,
          style: style.text.controllerCharge.copyWith(
            color: low ? style.colors.dangerSoft : null,
          ),
        ),
      ],
    );
  }
}
