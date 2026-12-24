import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controller_battery_glyph.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

/// Hub view for connected controllers and Bluetooth discovery/pairing.
/// Pure presentation: data and callbacks are provided by [ControllersContainer].
class ControllersPage extends StatelessWidget {
  const ControllersPage({
    super.key,
    required this.devices,
    this.bluetoothState = const BluetoothUnavailable(),
    this.selectedIndex = 0,
    this.batteries = const {},
    this.unmatchedBatteries = const [],
    this.errorMessage,
    this.onSelect,
    this.onPowerOnBluetooth,
    this.onToggleScan,
    this.onPairAndConnect,
    this.onConnect,
    this.onDisconnect,
    this.onForget,
  });

  final List<InputDeviceInfo> devices;
  final BluetoothState bluetoothState;
  final int selectedIndex;

  /// Battery of each controller that reports one, by input device path.
  final Map<String, ControllerBattery> batteries;

  /// Additional controller batteries not matched to a specific input device
  /// path (for example detachable left / right controller halves).
  final List<ControllerBattery> unmatchedBatteries;
  final String? errorMessage;

  final ValueChanged<int>? onSelect;
  final VoidCallback? onPowerOnBluetooth;
  final VoidCallback? onToggleScan;
  final ValueChanged<String>? onPairAndConnect;
  final ValueChanged<String>? onConnect;
  final ValueChanged<String>? onDisconnect;
  final ValueChanged<String>? onForget;

  @override
  Widget build(BuildContext context) {
    final items = buildControllersItems(
      devices: devices,
      bluetooth: bluetoothState,
      unmatchedBatteries: unmatchedBatteries,
    );
    final connectedItems = <({int index, ConnectedControllerItem item})>[];
    final groupedBatteries = <ControllerBattery>{};
    int? actionIndex;
    final bluetoothItems = <({int index, BluetoothDeviceItem item})>[];
    for (final entry in items.indexed) {
      switch (entry.$2) {
        case final ConnectedControllerItem item:
          connectedItems.add((index: entry.$1, item: item));
          groupedBatteries.addAll(item.detachableBatteries);
        case BluetoothActionItem():
          actionIndex = entry.$1;
        case final BluetoothDeviceItem item:
          bluetoothItems.add((index: entry.$1, item: item));
      }
    }
    final remainingUnmatched = [
      for (final battery in unmatchedBatteries)
        if (!groupedBatteries.contains(battery)) battery,
    ];
    final focusedItem =
        items.isNotEmpty && selectedIndex >= 0 && selectedIndex < items.length
        ? items[selectedIndex]
        : null;
    final showBluetooth = bluetoothState is! BluetoothUnavailable;

    return LauncherStyleScope.settings(
      child: Builder(
        builder: (context) {
          final style = context.style;
          final controllers = style.controllers;
          final strings = context.launcher.strings;
          return ColoredBox(
            color: style.colors.background,
            child: SafeArea(
              child: Column(
                children: [
                  PageHeaderBar(
                    icon: Icons.sports_esports_outlined,
                    title: strings.text('Controllers & Bluetooth'),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: controllers.pagePadding,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: controllers.contentMaxWidth,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SectionHeader(
                              icon: Icons.sports_esports_outlined,
                              title: strings.text('Connected controllers'),
                              subtitle: strings.controllerHelp,
                            ),
                            if (errorMessage != null) ...[
                              SizedBox(height: controllers.bannerGap),
                              _ErrorBanner(message: errorMessage!),
                            ],
                            SizedBox(height: controllers.sectionTitleGap),
                            if (connectedItems.isEmpty)
                              const _EmptyState()
                            else
                              for (final entry in connectedItems)
                                Padding(
                                  padding: EdgeInsets.only(
                                    bottom: controllers.cardGap,
                                  ),
                                  child: _DeviceCard(
                                    device: entry.item.device,
                                    bluetooth: entry.item.bluetooth,
                                    battery:
                                        batteries[entry.item.device.eventPath],
                                    children: entry.item.children,
                                    detachableBatteries:
                                        entry.item.detachableBatteries,
                                    selected: entry.index == selectedIndex,
                                    onTap: onSelect == null
                                        ? null
                                        : () {
                                            onSelect!(entry.index);
                                            final bt = entry.item.bluetooth;
                                            if (bt != null) {
                                              onDisconnect?.call(bt.address);
                                            }
                                          },
                                  ),
                                ),
                            if (remainingUnmatched.isNotEmpty)
                              for (final battery in remainingUnmatched)
                                Padding(
                                  padding: EdgeInsets.only(
                                    bottom: controllers.cardGap,
                                  ),
                                  child: _UnmatchedBatteryCard(
                                    battery: battery,
                                  ),
                                ),
                            if (showBluetooth) ...[
                              SizedBox(height: controllers.sectionTopGap),
                              _SectionHeader(
                                icon: Icons.bluetooth,
                                title: strings.text('Bluetooth'),
                                subtitle: strings.text(
                                  'Pair wireless controllers and manage saved devices.',
                                ),
                              ),
                              SizedBox(height: controllers.sectionTitleGap),
                              switch (bluetoothState) {
                                BluetoothPoweredOff() => _BluetoothActionCard(
                                  key: const Key('bluetooth-action-card'),
                                  icon: Icons.bluetooth_disabled,
                                  title: strings.text('Turn on Bluetooth'),
                                  subtitle: strings.text(
                                    'Bluetooth is currently turned off.',
                                  ),
                                  active: false,
                                  scanning: false,
                                  selected: actionIndex == selectedIndex,
                                  onTap: actionIndex == null
                                      ? null
                                      : () {
                                          onSelect?.call(actionIndex!);
                                          onPowerOnBluetooth?.call();
                                        },
                                ),
                                BluetoothReady(
                                  :final scanning,
                                  :final busyAddress,
                                ) =>
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      _BluetoothActionCard(
                                        key: const Key('bluetooth-action-card'),
                                        icon: scanning
                                            ? Icons.bluetooth_searching
                                            : Icons.search,
                                        title: strings.text(
                                          scanning
                                              ? 'Stop searching'
                                              : 'Search for controllers',
                                        ),
                                        subtitle: strings.text(
                                          scanning
                                              ? 'Searching for nearby controllers…'
                                              : 'Put your controller in pairing mode to find it.',
                                        ),
                                        active: scanning,
                                        scanning: scanning,
                                        selected: actionIndex == selectedIndex,
                                        onTap: actionIndex == null
                                            ? null
                                            : () {
                                                onSelect?.call(actionIndex!);
                                                onToggleScan?.call();
                                              },
                                      ),
                                      if (bluetoothItems.isNotEmpty) ...[
                                        SizedBox(height: controllers.cardGap),
                                        for (final entry in bluetoothItems)
                                          Padding(
                                            padding: EdgeInsets.only(
                                              bottom: controllers.cardGap,
                                            ),
                                            child: _BluetoothDeviceCard(
                                              device: entry.item.device,
                                              busy:
                                                  busyAddress ==
                                                  entry.item.device.address,
                                              selected:
                                                  entry.index == selectedIndex,
                                              onTap: onSelect == null
                                                  ? null
                                                  : () {
                                                      onSelect!(entry.index);
                                                      _activateBluetoothDevice(
                                                        entry.item.device,
                                                      );
                                                    },
                                            ),
                                          ),
                                      ],
                                    ],
                                  ),
                                BluetoothError(:final message) => _ErrorBanner(
                                  message: strings.text(message),
                                ),
                                BluetoothUnavailable() =>
                                  const SizedBox.shrink(),
                              },
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  _Footer(focused: focusedItem, bluetoothState: bluetoothState),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _activateBluetoothDevice(BluetoothDevice device) {
    if (device.connected) {
      onDisconnect?.call(device.address);
    } else if (device.paired) {
      onConnect?.call(device.address);
    } else {
      onPairAndConnect?.call(device.address);
    }
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    return Row(
      children: [
        Icon(icon, color: style.colors.accent, size: controllers.introIconSize),
        SizedBox(width: controllers.introIconGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: style.text.dialogTitle),
              SizedBox(height: controllers.introTitleGap),
              Text(subtitle, style: style.text.bodyMuted),
            ],
          ),
        ),
      ],
    );
  }
}

String _virtualTargetLabel(String target) => switch (target) {
  'ds5' => 'DualSense',
  'xb360' => 'Xbox 360',
  _ => target,
};

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    this.bluetooth,
    this.battery,
    this.children = const [],
    this.detachableBatteries = const [],
    this.onTap,
    this.selected = false,
  });

  final InputDeviceInfo device;
  final BluetoothDevice? bluetooth;
  final ControllerBattery? battery;
  final List<ControllerChildDevice> children;
  final List<ControllerBattery> detachableBatteries;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    final isBluetooth = bluetooth != null;
    final isBuiltin = device.origin == InputDeviceOrigin.builtin;
    final card = FocusFrame(
      active: selected,
      radius: controllers.cardRadius,
      child: Material(
        color: style.colors.tile,
        borderRadius: controllers.cardBorderRadius,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: controllers.cardPadding,
            child: Row(
              children: [
                Container(
                  width: controllers.cardIconBox,
                  height: controllers.cardIconBox,
                  decoration: controllers.cardIconBackground,
                  child: Icon(
                    Icons.sports_esports_outlined,
                    color: style.colors.accent,
                    size: controllers.cardIconSize,
                  ),
                ),
                SizedBox(width: controllers.cardIconGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              device.name,
                              overflow: TextOverflow.ellipsis,
                              style: style.text.menuItem,
                            ),
                          ),
                          if (isBuiltin && device.virtualTarget != null) ...[
                            SizedBox(width: controllers.cardMetaGap * 2),
                            DecoratedBox(
                              decoration: controllers.statusChip(
                                style.colors.accent,
                              ),
                              child: Padding(
                                padding: controllers.statusPadding,
                                child: Text(
                                  '${strings.text('Emulating')}: ${_virtualTargetLabel(device.virtualTarget!)}',
                                  style: style.text.chipLabel.copyWith(
                                    color: style.colors.accent,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      SizedBox(height: controllers.cardTextGap),
                      Row(
                        children: [
                          if (isBluetooth) ...[
                            Icon(
                              Icons.bluetooth_connected,
                              color: style.colors.accent,
                              size: controllers.chipIconSize,
                            ),
                            SizedBox(width: controllers.cardMetaGap),
                          ],
                          Expanded(
                            child: Text(
                              isBluetooth
                                  ? bluetooth!.address
                                  : isBuiltin
                                  ? strings.text('Built-in')
                                  : device.eventPath,
                              overflow: TextOverflow.ellipsis,
                              style: style.text.captionMono,
                            ),
                          ),
                        ],
                      ),
                      if (device.error != null)
                        Text(
                          device.error!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: style.text.caption.copyWith(
                            color: style.colors.dangerSoft,
                          ),
                        ),
                    ],
                  ),
                ),
                if (battery != null) ...[
                  ControllerBatteryBadge(battery: battery),
                  SizedBox(width: controllers.cardBatteryGap),
                ] else if (bluetooth?.batteryPercent case final percent?) ...[
                  ControllerBatteryBadge(
                    battery: ControllerBattery(
                      name: device.name,
                      percent: percent,
                    ),
                  ),
                  SizedBox(width: controllers.cardBatteryGap),
                ],
                _StatusChip(
                  label: switch (device.status) {
                    InputDeviceStatus.connected => strings.text('Connected'),
                    InputDeviceStatus.disconnected => strings.text(
                      'Disconnected',
                    ),
                    InputDeviceStatus.unavailable => strings.text(
                      'Unavailable',
                    ),
                  },
                  tone: controllers.statusTone(connected: device.isConnected),
                  labelColor: controllers.statusLabel(
                    connected: device.isConnected,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final totalRows = detachableBatteries.length + children.length;
    if (totalRows == 0) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card,
        for (var i = 0; i < detachableBatteries.length; i++)
          _DetachableBatteryRow(
            battery: detachableBatteries[i],
            isLast: i == detachableBatteries.length - 1 && children.isEmpty,
          ),
        for (var i = 0; i < children.length; i++)
          _ChildDeviceRow(child: children[i], isLast: i == children.length - 1),
      ],
    );
  }
}

class _DetachableBatteryRow extends StatelessWidget {
  const _DetachableBatteryRow({required this.battery, required this.isLast});

  final ControllerBattery battery;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    final linkLabel = strings.text(battery.docked ? 'Attached' : 'Wireless');
    return Padding(
      padding: EdgeInsets.only(
        left: controllers.cardIconBox * .55,
        top: controllers.cardTextGap,
      ),
      child: Row(
        children: [
          Text(
            isLast ? '└─' : '├─',
            style: style.text.captionMono.copyWith(color: style.colors.muted),
          ),
          SizedBox(width: controllers.cardMetaGap * 2),
          Icon(
            battery.docked
                ? Icons.dock_outlined
                : Icons.sports_esports_outlined,
            color: style.colors.muted,
            size: controllers.chipIconSize * 1.2,
          ),
          SizedBox(width: controllers.cardMetaGap * 1.5),
          Expanded(
            child: Text(
              '${battery.name} · $linkLabel',
              overflow: TextOverflow.ellipsis,
              style: style.text.caption.copyWith(color: style.colors.muted),
            ),
          ),
          ControllerBatteryBadge(battery: battery),
        ],
      ),
    );
  }
}

class _ChildDeviceRow extends StatelessWidget {
  const _ChildDeviceRow({required this.child, required this.isLast});

  final ControllerChildDevice child;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    final icon = switch (child.role) {
      ControllerChildRole.motionSensors => Icons.screen_rotation_outlined,
      ControllerChildRole.touchpad => Icons.touch_app_outlined,
      ControllerChildRole.audio => Icons.headset_outlined,
      ControllerChildRole.keyboard => Icons.keyboard_outlined,
      ControllerChildRole.mouse => Icons.mouse_outlined,
    };
    return Padding(
      padding: EdgeInsets.only(
        left: controllers.cardIconBox * .55,
        top: controllers.cardTextGap,
      ),
      child: Row(
        children: [
          Text(
            isLast ? '└─' : '├─',
            style: style.text.captionMono.copyWith(color: style.colors.muted),
          ),
          SizedBox(width: controllers.cardMetaGap * 2),
          Icon(
            icon,
            color: style.colors.muted,
            size: controllers.chipIconSize * 1.2,
          ),
          SizedBox(width: controllers.cardMetaGap * 1.5),
          Expanded(
            child: Text(
              strings.text(child.label),
              overflow: TextOverflow.ellipsis,
              style: style.text.caption.copyWith(color: style.colors.muted),
            ),
          ),
          Text(
            child.device.eventPath,
            style: style.text.captionMono.copyWith(color: style.colors.muted),
          ),
        ],
      ),
    );
  }
}

class _UnmatchedBatteryCard extends StatelessWidget {
  const _UnmatchedBatteryCard({required this.battery});

  final ControllerBattery battery;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    return Material(
      color: style.colors.tile,
      borderRadius: controllers.cardBorderRadius,
      child: Container(
        padding: controllers.cardPadding,
        child: Row(
          children: [
            Container(
              width: controllers.cardIconBox,
              height: controllers.cardIconBox,
              decoration: controllers.cardIconBackground,
              child: Icon(
                Icons.battery_std_rounded,
                color: style.colors.accent,
                size: controllers.cardIconSize,
              ),
            ),
            SizedBox(width: controllers.cardIconGap),
            Expanded(
              child: Text(
                battery.name,
                overflow: TextOverflow.ellipsis,
                style: style.text.menuItem,
              ),
            ),
            ControllerBatteryBadge(battery: battery),
          ],
        ),
      ),
    );
  }
}

class _BluetoothActionCard extends StatelessWidget {
  const _BluetoothActionCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.active,
    required this.scanning,
    required this.selected,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool active;
  final bool scanning;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    return FocusFrame(
      active: selected,
      radius: controllers.cardRadius,
      child: Material(
        color: style.colors.tile,
        borderRadius: controllers.cardBorderRadius,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: controllers.cardPadding,
            child: Row(
              children: [
                Container(
                  width: controllers.cardIconBox,
                  height: controllers.cardIconBox,
                  decoration: controllers.bluetoothIconBackground(
                    active: active || selected,
                  ),
                  child: scanning
                      ? Center(
                          child: SizedBox(
                            width: controllers.spinnerSize,
                            height: controllers.spinnerSize,
                            child: CircularProgressIndicator(
                              strokeWidth: controllers.spinnerStroke,
                              color: style.colors.accent,
                            ),
                          ),
                        )
                      : Icon(
                          icon,
                          color: active || selected
                              ? style.colors.accent
                              : style.colors.muted,
                          size: controllers.cardIconSize,
                        ),
                ),
                SizedBox(width: controllers.cardIconGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: style.text.menuItem),
                      SizedBox(height: controllers.cardTextGap),
                      Text(subtitle, style: style.text.bodyMuted),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  color: selected ? style.colors.accent : style.colors.muted,
                  size: controllers.cardChevronSize,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BluetoothDeviceCard extends StatelessWidget {
  const _BluetoothDeviceCard({
    required this.device,
    required this.busy,
    required this.selected,
    this.onTap,
  });

  final BluetoothDevice device;
  final bool busy;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;

    final String statusLabel;
    final Color tone;
    final Color labelColor;
    if (busy) {
      statusLabel = strings.text(device.paired ? 'Connecting…' : 'Pairing…');
      tone = controllers.busyTone;
      labelColor = controllers.busyLabel;
    } else if (device.connected) {
      statusLabel = strings.text('Connected');
      tone = controllers.statusTone(connected: true);
      labelColor = controllers.statusLabel(connected: true);
    } else if (device.paired) {
      statusLabel = strings.text('Paired');
      tone = controllers.pairedTone;
      labelColor = controllers.pairedLabel;
    } else {
      statusLabel = strings.text('Available');
      tone = controllers.availableTone;
      labelColor = controllers.availableLabel;
    }

    return FocusFrame(
      active: selected,
      radius: controllers.cardRadius,
      child: Material(
        color: style.colors.tile,
        borderRadius: controllers.cardBorderRadius,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: controllers.cardPadding,
            child: Row(
              children: [
                Container(
                  width: controllers.cardIconBox,
                  height: controllers.cardIconBox,
                  decoration: controllers.bluetoothIconBackground(
                    active: device.isGamepad || device.paired,
                  ),
                  child: Icon(
                    device.isGamepad
                        ? Icons.sports_esports_outlined
                        : Icons.bluetooth,
                    color: device.isGamepad || device.paired
                        ? style.colors.accent
                        : style.colors.muted,
                    size: controllers.cardIconSize,
                  ),
                ),
                SizedBox(width: controllers.cardIconGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        device.name.isEmpty ? device.address : device.name,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.menuItem,
                      ),
                      SizedBox(height: controllers.cardTextGap),
                      Text(
                        device.address,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.captionMono,
                      ),
                    ],
                  ),
                ),
                if (device.batteryPercent case final percent?) ...[
                  ControllerBatteryBadge(
                    battery: ControllerBattery(
                      name: device.name,
                      percent: percent,
                    ),
                  ),
                  SizedBox(width: controllers.cardBatteryGap),
                ],
                _StatusChip(
                  label: statusLabel,
                  tone: tone,
                  labelColor: labelColor,
                  spinning: busy,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
    required this.label,
    required this.tone,
    required this.labelColor,
    this.spinning = false,
  });

  final String label;
  final Color tone;
  final Color labelColor;
  final bool spinning;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    return DecoratedBox(
      decoration: controllers.statusChip(tone),
      child: Padding(
        padding: controllers.statusPadding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (spinning)
              SizedBox(
                width: controllers.statusDotSize,
                height: controllers.statusDotSize,
                child: CircularProgressIndicator(
                  strokeWidth: controllers.spinnerStroke,
                  color: tone,
                ),
              )
            else
              Icon(Icons.circle, color: tone, size: controllers.statusDotSize),
            SizedBox(width: controllers.statusDotGap),
            Text(
              label,
              style: style.text.chipLabel.copyWith(color: labelColor),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    return Container(
      padding: controllers.emptyPadding,
      decoration: controllers.emptyPanel,
      child: Column(
        children: [
          Icon(
            Icons.gamepad_outlined,
            color: style.colors.muted,
            size: controllers.emptyIconSize,
          ),
          SizedBox(height: controllers.emptyIconGap),
          Text(
            strings.text('No controllers detected'),
            style: style.text.menuItem,
          ),
          SizedBox(height: controllers.emptyTextGap),
          Text(
            strings.text('Connect a controller and refresh the list.'),
            textAlign: TextAlign.center,
            style: style.text.bodyMuted,
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    return Container(
      padding: controllers.bannerPadding,
      decoration: controllers.errorBanner,
      child: Row(
        children: [
          Icon(Icons.warning_amber_rounded, color: style.colors.dangerSoft),
          SizedBox(width: controllers.bannerIconGap),
          Expanded(child: Text(message, style: style.text.body)),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.focused, required this.bluetoothState});

  final ControllersItem? focused;
  final BluetoothState bluetoothState;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final gap = SizedBox(width: context.style.settings.footerHintGap);
    final ready = bluetoothState is BluetoothReady
        ? bluetoothState as BluetoothReady
        : null;
    final scanning = ready?.scanning ?? false;
    final busyAddress = ready?.busyAddress;

    String? aLabel;
    var xLabel = 'Refresh';

    switch (focused) {
      case ConnectedControllerItem(:final bluetooth):
        if (bluetooth != null && busyAddress != bluetooth.address) {
          aLabel = 'Disconnect';
          if (bluetooth.paired) xLabel = 'Forget';
        }
      case BluetoothActionItem():
        if (bluetoothState is BluetoothPoweredOff) {
          aLabel = 'Turn on Bluetooth';
        } else if (ready != null) {
          aLabel = scanning ? 'Stop searching' : 'Search';
        }
      case BluetoothDeviceItem(:final device):
        if (busyAddress != device.address) {
          if (device.connected) {
            aLabel = 'Disconnect';
            if (device.paired) xLabel = 'Forget';
          } else if (device.paired) {
            aLabel = 'Connect';
            xLabel = 'Forget';
          } else {
            aLabel = 'Pair & connect';
          }
        }
      case null:
        break;
    }

    return ControllerHintBar(
      children: [
        if (ready != null) ...[
          ControllerHint(
            button: 'Y',
            label: strings.text(scanning ? 'Stop searching' : 'Search'),
          ),
          gap,
        ],
        ControllerHint(button: 'X', label: strings.text(xLabel)),
        if (aLabel != null) ...[
          gap,
          ControllerHint(button: 'A', label: strings.text(aLabel)),
        ],
        gap,
        ControllerHint(button: 'B', label: strings.text('Back')),
      ],
    );
  }
}
