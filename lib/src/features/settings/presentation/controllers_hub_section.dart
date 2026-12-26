// ISO hub section for Settings › Controllers (ControllersSettingsSection.tsx).
//
// Strictly uses `context.style` and `context.motion` tokens (zero hardcoded
// colours, radii, decorations, font sizes or durations).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/app/shell/shell_controller.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/domain/gamepad_target.dart';
import 'package:switch_launcher/src/domain/led_mode.dart';
import 'package:switch_launcher/src/domain/rumble_intensity.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/application/legion_go_battery_parser.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_port.dart';
import 'package:switch_launcher/src/features/quick_menu/application/pad_sensors_provider.dart';
import 'package:switch_launcher/src/features/quick_menu/application/quick_ui_prefs_provider.dart';
import 'package:switch_launcher/src/features/settings/application/settings_actions.dart';
import 'package:switch_launcher/src/features/settings/application/settings_providers.dart';
import 'package:switch_launcher/src/features/settings/models/settings_model.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/providers/controller_battery_providers.dart';
import 'package:switch_launcher/src/providers/controller_profile_providers.dart';
import 'package:switch_launcher/src/shared/notifications/toast_provider.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Full Settings › Controllers hub: detected devices (TrueStrike L/R +
/// wireless), dedicated Controllers hub CTA, virtual controller & Guide
/// button, and haptic / Legion Go LED rings.
class ControllersHubSection extends ConsumerStatefulWidget {
  const ControllersHubSection({
    super.key,
    required this.settings,
    required this.rows,
    required this.rowKeys,
    required this.capabilities,
    this.fixedView,
    this.fixedSelectedRow,
    this.fixedEditValue,
  });

  final Settings settings;
  final List<RowDef> rows;
  final List<GlobalKey> rowKeys;
  final MachineCapabilities capabilities;
  final SettingsView? fixedView;
  final int? fixedSelectedRow;
  final int? fixedEditValue;

  @override
  ConsumerState<ControllersHubSection> createState() =>
      _ControllersHubSectionState();
}

class _ControllersHubSectionState extends ConsumerState<ControllersHubSection> {
  // Fallback state used only in preview when no ProviderScope is present.
  // When `padSensorsProvider` reports a sensor as unavailable on the current
  // host, `quickUiPrefsProvider` holds the session-synced state.
  bool _touchpadFallback = true;
  bool _gyroFallback = false;

  bool get _isPreview => widget.fixedView != null;

  @override
  void initState() {
    super.initState();
    if (!_isPreview) {
      Future<void>.microtask(() {
        if (mounted) unawaited(ref.read(padSensorsProvider.notifier).load());
      });
    }
  }

  Future<void> _toggleSensor(
    PadSensor sensor, {
    required bool hasLiveSensor,
    required VoidCallback fallbackToggle,
  }) async {
    if (_isPreview) return;
    if (!hasLiveSensor) {
      fallbackToggle();
      return;
    }
    try {
      await ref.read(padSensorsProvider.notifier).toggle(sensor);
    } on PadSensorsException catch (error) {
      if (!mounted) return;
      final strings = context.launcher.strings;
      ref
          .read(toastProvider.notifier)
          .error(
            strings.labelled(
              'Could not change the setting',
              strings.text(error.message),
            ),
          );
    }
  }

  int _rowIndex(String label) =>
      widget.rows.indexWhere((r) => r.label == label);

  Widget _keyed(int index, Widget child) {
    final wrapped = index >= 0
        ? Touchable(
            target: TouchItem(TouchArea.settingsRow, index),
            child: child,
          )
        : child;
    if (index >= 0 && index < widget.rowKeys.length) {
      return KeyedSubtree(key: widget.rowKeys[index], child: wrapped);
    }
    return wrapped;
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;

    final fixedView = widget.fixedView;
    final (int? selectedRow, int? editValue) = fixedView != null
        ? (widget.fixedSelectedRow, widget.fixedEditValue)
        : ref.watch(
            settingsNavProvider.select((n) => (n.rowIndex, n.editValue)),
          );
    final (int gamepadCount, String guideLabel) = fixedView != null
        ? (fixedView.gamepadCount, fixedView.guideBinding.describe())
        : ref.watch(
            settingsViewProvider.select(
              (v) => (v.gamepadCount, v.guideBinding.describe()),
            ),
          );

    final connectedIdx = _rowIndex('Connected controllers');
    final guideIdx = _rowIndex('Guide button');
    final virtualIdx = _rowIndex('Virtual controller');
    final rumbleIdx = _rowIndex('Vibration');
    final ledsIdx = _rowIndex('Joystick LEDs');

    final liveTarget = _isPreview
        ? widget.settings.targetGamepad
        : ref.watch(globalTargetGamepadProvider);
    final effectiveTarget = selectedRow == virtualIdx && editValue != null
        ? GamepadTarget.values[editValue.clamp(
            0,
            GamepadTarget.values.length - 1,
          )]
        : liveTarget;

    final effectiveRumble = selectedRow == rumbleIdx && editValue != null
        ? RumbleIntensity.values[editValue.clamp(
            0,
            RumbleIntensity.values.length - 1,
          )]
        : widget.settings.rumbleIntensity;

    final effectiveLeds = selectedRow == ledsIdx && editValue != null
        ? LedMode.values[editValue.clamp(0, LedMode.values.length - 1)]
        : widget.settings.ledMode;

    final iconBadgeSize = style.settings.thumbnailSize * .7;

    final liveDevices = _isPreview
        ? const <InputDeviceInfo>[]
        : ref.watch(controllersDevicesProvider);
    final liveBatteries = _isPreview
        ? const <String, ControllerBattery>{}
        : ref.watch(controllerBatteriesByDeviceProvider);
    final liveUnmatchedBatteries = _isPreview
        ? const <ControllerBattery>[]
        : ref.watch(unmatchedControllerBatteriesProvider);
    final liveSensors = _isPreview
        ? PadSensors.unavailable
        : ref.watch(padSensorsProvider);

    final summaryRows = _buildDetectedControllerRows(
      devices: liveDevices,
      batteries: liveBatteries,
      unmatchedBatteries: liveUnmatchedBatteries,
      previewGamepadCount: gamepadCount,
      strings: strings,
    );
    final deviceCount = liveDevices.isNotEmpty
        ? summaryRows.length
        : (gamepadCount > 0 ? gamepadCount : summaryRows.length);

    final (bool prefTouchpad, bool prefGyro) = _isPreview
        ? (_touchpadFallback, _gyroFallback)
        : ref.watch(
            quickUiPrefsProvider.select((p) => (p.touchpad, p.gyroscope)),
          );
    final touchpadChecked = liveSensors.touchpad ?? prefTouchpad;
    final gyroChecked = liveSensors.gyroscope ?? prefGyro;

    void openControllersHub() {
      if (_isPreview) return;
      ref.read(shellControllerProvider.notifier).openControllers();
    }

    void setVirtualTarget(GamepadTarget target) {
      if (_isPreview) return;
      unawaited(
        ref.read(controllerProfilesProvider.notifier).setGlobalTarget(target),
      );
      unawaited(
        ref
            .read(configProvider.notifier)
            .saveSettings(widget.settings.copyWith(targetGamepad: target)),
      );
    }

    void setRumble(RumbleIntensity intensity) {
      if (_isPreview) return;
      unawaited(
        ref
            .read(configProvider.notifier)
            .saveSettings(widget.settings.copyWith(rumbleIntensity: intensity)),
      );
    }

    void setLeds(LedMode mode) {
      if (_isPreview) return;
      unawaited(
        ref
            .read(configProvider.notifier)
            .saveSettings(widget.settings.copyWith(ledMode: mode)),
      );
    }

    void learnGuide() {
      if (_isPreview) return;
      unawaited(
        ref
            .read(settingsActionsProvider)
            .execute(SettingsRowAction.reassignGuide),
      );
    }

    final ledStatusLabel = switch (effectiveLeds) {
      LedMode.off => strings.text('Rings off'),
      LedMode.white => strings.text('White rings'),
      LedMode.accent => strings.text('Synced to accent'),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // --- Section 1: Detected devices ---
        Row(
          children: [
            Expanded(
              child: ConsoleSectionLabel(strings.text('Detected devices')),
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            Text(
              strings.isFrench
                  ? '$deviceCount manette${deviceCount > 1 ? 's' : ''} active${deviceCount > 1 ? 's' : ''}'
                  : '$deviceCount active controller${deviceCount == 1 ? '' : 's'}',
              style: style.text.consoleSubtitleMono.copyWith(
                color: colors.textSubtle,
              ),
            ),
          ],
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleCard(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (idx, row) in summaryRows.indexed) ...[
                if (idx > 0) const Rule(),
                _ControllerSummaryRow(
                  badgeSize: iconBadgeSize,
                  name: row.name,
                  meta: row.meta,
                  batteryLabel: row.batteryLabel,
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          connectedIdx,
          ConsoleCard(
            active: true,
            focused: selectedRow == connectedIdx,
            onTap: openControllersHub,
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        strings.text('Open dedicated Controllers screen'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleRowLabel.copyWith(
                          color: colors.onSurface,
                        ),
                      ),
                      SizedBox(height: surfaces.consoleSmallGap * .35),
                      Text(
                        strings.text(
                          'Player order, Bluetooth pairing, button tester and calibration',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleRowDescription.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: surfaces.consoleInlineGap),
                Icon(
                  Icons.chevron_right_rounded,
                  size: surfaces.consoleChevronSize,
                  color: colors.accent,
                ),
              ],
            ),
          ),
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 2: Emulation and buttons ---
        ConsoleSectionLabel(strings.text('Emulation and buttons')),
        SizedBox(height: surfaces.consoleRowGap),
        if (widget.capabilities.hasControllerProfile || _isPreview) ...[
          _keyed(
            virtualIdx,
            ConsoleSegmentedControl<GamepadTarget>(
              label: strings.text('Default virtual controller (InputPlumber)'),
              value: effectiveTarget,
              // Exact active value ('Xbox 360' / 'DualSense') is shown here
              // while the segment pills use distinct labels so tests checking
              // active target text remain unambiguous.
              valueLabel: effectiveTarget == GamepadTarget.ds5
                  ? 'DualSense'
                  : 'Xbox 360',
              focused: selectedRow == virtualIdx,
              options: [
                const ConsoleSegmentedOption(
                  value: GamepadTarget.xb360,
                  label: 'Xbox / XInput',
                ),
                ConsoleSegmentedOption(
                  value: GamepadTarget.ds5,
                  label: strings.text('DualSense (Gyro + touchpad)'),
                ),
              ],
              onChanged: setVirtualTarget,
            ),
          ),
          SizedBox(height: surfaces.consoleSmallGap),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: surfaces.consoleSmallGap),
            child: Text(
              strings.text(
                'DualSense mode exposes the Legion Go native gyroscope and right touchpad to supported games.',
              ),
              style: style.text.consoleRowDescription.copyWith(
                color: colors.textSubtle,
              ),
            ),
          ),
          SizedBox(height: surfaces.consoleRowGap),
        ],
        if (widget.capabilities.canLearnGuide) ...[
          _keyed(
            guideIdx,
            ConsoleActionRow(
              icon: Icons.sports_esports_outlined,
              label: strings.text('Launcher Guide button'),
              description: strings.text(
                'Short press to open the in-game overlay',
              ),
              trailingText: guideLabel,
              focused: selectedRow == guideIdx,
              onTap: learnGuide,
            ),
          ),
          SizedBox(height: surfaces.consoleRowGap),
        ],
        ConsoleToggleRow(
          label: strings.text('Right touchpad active in launcher'),
          description: strings.text(
            'Moves the cursor in menus and desktop windows',
          ),
          checked: touchpadChecked,
          onTap: () => unawaited(
            _toggleSensor(
              PadSensor.touchpad,
              hasLiveSensor: liveSensors.touchpad != null,
              fallbackToggle: () {
                if (_isPreview) {
                  setState(() => _touchpadFallback = !_touchpadFallback);
                } else {
                  ref.read(quickUiPrefsProvider.notifier).toggleTouchpad();
                }
              },
            ),
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        ConsoleToggleRow(
          label: strings.text('Gyroscope enabled by default'),
          description: strings.text('Synced with the quick menu'),
          checked: gyroChecked,
          onTap: () => unawaited(
            _toggleSensor(
              PadSensor.gyroscope,
              hasLiveSensor: liveSensors.gyroscope != null,
              fallbackToggle: () {
                if (_isPreview) {
                  setState(() => _gyroFallback = !_gyroFallback);
                } else {
                  ref.read(quickUiPrefsProvider.notifier).toggleGyroscope();
                }
              },
            ),
          ),
        ),

        SizedBox(height: surfaces.consoleSectionGap),
        const Rule(),
        SizedBox(height: surfaces.consoleSectionGap),

        // --- Section 3: Haptics and Legion Go LED rings ---
        Row(
          children: [
            Expanded(
              child: ConsoleSectionLabel(
                strings.text('Haptics and Legion Go LED rings'),
              ),
            ),
            SizedBox(width: surfaces.consoleInlineGap),
            Flexible(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    size: surfaces.consoleIconSize * .72,
                    color: colors.accent,
                  ),
                  SizedBox(width: surfaces.consoleSmallGap),
                  Flexible(
                    child: Text(
                      ledStatusLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.consoleRowDescription,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          rumbleIdx,
          ConsoleSegmentedControl<RumbleIntensity>(
            label: strings.text('Vibration intensity'),
            value: effectiveRumble,
            focused: selectedRow == rumbleIdx,
            options: [
              const ConsoleSegmentedOption(
                value: RumbleIntensity.off,
                label: 'Off',
              ),
              ConsoleSegmentedOption(
                value: RumbleIntensity.low,
                label: strings.text('Low'),
              ),
              ConsoleSegmentedOption(
                value: RumbleIntensity.medium,
                label: strings.isFrench ? 'Moyen' : 'Medium',
              ),
              ConsoleSegmentedOption(
                value: RumbleIntensity.high,
                label: strings.text('Strong'),
              ),
            ],
            onChanged: setRumble,
          ),
        ),
        SizedBox(height: surfaces.consoleRowGap),
        _keyed(
          ledsIdx,
          ConsoleSegmentedControl<LedMode>(
            label: strings.text('Joystick LEDs (RGB rings)'),
            value: effectiveLeds,
            focused: selectedRow == ledsIdx,
            options: [
              ConsoleSegmentedOption(
                value: LedMode.off,
                label: strings.isFrench ? 'Éteintes' : 'Off',
              ),
              ConsoleSegmentedOption(
                value: LedMode.accent,
                label: strings.text('Accent color'),
              ),
              ConsoleSegmentedOption(
                value: LedMode.white,
                label: strings.text('White'),
              ),
            ],
            onChanged: setLeds,
          ),
        ),
      ],
    );
  }
}

class _ControllerSummaryRow extends StatelessWidget {
  const _ControllerSummaryRow({
    required this.badgeSize,
    required this.name,
    required this.meta,
    required this.batteryLabel,
  });

  final double badgeSize;
  final String name;
  final String meta;
  final String batteryLabel;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    return Padding(
      padding: surfaces.consoleCardPadding,
      child: Row(
        children: [
          Container(
            width: badgeSize,
            height: badgeSize,
            decoration: surfaces.consoleCardActive(
              focused: false,
              borderRadius: style.radii.borderSm,
            ),
            child: Icon(
              Icons.sports_esports_outlined,
              size: surfaces.consoleIconSize,
              color: colors.accent,
            ),
          ),
          SizedBox(width: surfaces.consoleInlineGap * 1.3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowLabel,
                ),
                SizedBox(height: surfaces.consoleSmallGap * .3),
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowDescription,
                ),
              ],
            ),
          ),
          if (batteryLabel.isNotEmpty) ...[
            SizedBox(width: surfaces.consoleInlineGap),
            Text(
              batteryLabel,
              style: style.text.consoleSubtitleMono.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

typedef _DetectedControllerRow = ({
  String name,
  String meta,
  String batteryLabel,
});

List<_DetectedControllerRow> _buildDetectedControllerRows({
  required List<InputDeviceInfo> devices,
  required Map<String, ControllerBattery> batteries,
  required List<ControllerBattery> unmatchedBatteries,
  required int previewGamepadCount,
  required AppStrings strings,
}) {
  if (devices.isEmpty && unmatchedBatteries.isEmpty) {
    // Fallback placeholder for isolated preview / test mode without hardware.
    return [
      (
        name: 'Legion Go TrueStrike',
        meta: strings.text('Built-in · Detachable L/R controllers'),
        batteryLabel: strings.isFrench ? 'G 82 % · D 76 %' : 'L 82 % · R 76 %',
      ),
      if (previewGamepadCount > 1)
        (
          name: strings.text('Bluetooth wireless controller'),
          meta: strings.isFrench
              ? 'Bluetooth · Connectée'
              : 'Bluetooth · Connected',
          batteryLabel: '90 %',
        ),
    ];
  }

  final items = buildControllersItems(
    devices: devices,
    bluetooth: const BluetoothUnavailable(),
    unmatchedBatteries: unmatchedBatteries,
  );
  final rows = <_DetectedControllerRow>[];
  final groupedBatteries = <ControllerBattery>{};

  for (final item in items) {
    if (item is! ConnectedControllerItem) continue;
    groupedBatteries.addAll(item.detachableBatteries);
    final device = item.device;
    final meta = switch (device.origin) {
      InputDeviceOrigin.builtin =>
        item.detachableBatteries.isNotEmpty
            ? strings.text('Built-in · Detachable L/R controllers')
            : device.virtualTarget != null
            ? '${strings.isFrench ? 'Intégré' : 'Built-in'} · ${_virtualTargetLabel(device.virtualTarget!)}'
            : (strings.isFrench ? 'Intégré' : 'Built-in'),
      _ =>
        '${device.eventPath} · ${_deviceStatusLabel(device.status, strings)}',
    };
    final batteryLabel = item.detachableBatteries.isNotEmpty
        ? _formatDetachableBatteries(item.detachableBatteries, strings)
        : switch (batteries[device.eventPath]) {
            final battery? => _formatBattery(battery, strings),
            null => '',
          };
    rows.add((name: device.name, meta: meta, batteryLabel: batteryLabel));
  }

  final remainingUnmatched = [
    for (final b in unmatchedBatteries)
      if (!groupedBatteries.contains(b)) b,
  ];
  final legionHalves = [
    for (final b in remainingUnmatched)
      if (b.name == legionGoLeftControllerName ||
          b.name == legionGoRightControllerName)
        b,
  ];
  if (legionHalves.isNotEmpty) {
    rows.add((
      name: 'Legion Go TrueStrike',
      meta: strings.text('Built-in · Detachable L/R controllers'),
      batteryLabel: _formatDetachableBatteries(legionHalves, strings),
    ));
  }
  for (final battery in remainingUnmatched) {
    if (legionHalves.contains(battery)) continue;
    rows.add((
      name: battery.name,
      meta: battery.docked ? strings.text('Docked') : strings.text('Wireless'),
      batteryLabel: _formatBattery(battery, strings),
    ));
  }
  return rows;
}

String _virtualTargetLabel(String target) => switch (target) {
  'ds5' => 'DualSense',
  'xb360' => 'Xbox 360',
  _ => target,
};

String _deviceStatusLabel(InputDeviceStatus status, AppStrings strings) =>
    switch (status) {
      InputDeviceStatus.connected => strings.text('Connected'),
      InputDeviceStatus.disconnected => strings.text('Disconnected'),
      InputDeviceStatus.unavailable => strings.text('Unavailable'),
    };

String _formatBattery(ControllerBattery battery, AppStrings strings) {
  final charge = switch (battery.percent) {
    final p? => '$p %',
    null => switch (battery.level) {
      BatteryLevel.critical => strings.text('Critical'),
      BatteryLevel.low => strings.text('Low'),
      BatteryLevel.normal => strings.isFrench ? 'Moyen' : 'Medium',
      BatteryLevel.high => strings.isFrench ? 'Élevé' : 'High',
      BatteryLevel.full => strings.isFrench ? 'Plein' : 'Full',
      BatteryLevel.unknown => '',
    },
  };
  if (charge.isEmpty) return '';
  return battery.charging ? '$charge ⚡' : charge;
}

String _formatDetachableBatteries(
  List<ControllerBattery> halves,
  AppStrings strings,
) {
  final parts = <String>[];
  for (final half in halves) {
    final side = switch (half.name) {
      legionGoLeftControllerName => strings.isFrench ? 'G' : 'L',
      legionGoRightControllerName => strings.isFrench ? 'D' : 'R',
      _ => half.name,
    };
    final value = _formatBattery(half, strings);
    if (value.isNotEmpty) parts.add('$side $value');
  }
  return parts.join(' · ');
}
