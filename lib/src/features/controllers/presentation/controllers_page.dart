import 'package:launcher_input/launcher_input.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_device.dart';
import 'package:switch_launcher/src/features/bluetooth/models/bluetooth_state.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_navigation_provider.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/features/controllers/presentation/controller_summary.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_frame.dart';
import 'package:switch_launcher/src/features/settings/presentation/settings_preview.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

typedef _Entry<T extends ControllersItem> = ({int index, T item});

/// Hub view for connected controllers and Bluetooth discovery/pairing.
/// Pure presentation: data and callbacks are provided by [ControllersContainer].
class ControllersPage extends StatefulWidget {
  const ControllersPage({
    super.key,
    required this.devices,
    this.bluetoothState = const BluetoothUnavailable(),
    this.selectedIndex = 0,
    this.batteries = const {},
    this.unmatchedBatteries = const [],
    this.errorMessage,
    this.fixedStatus,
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

  /// Readings of the top bar frozen for previews; null follows the machine.
  final SettingsBarStatus? fixedStatus;

  final ValueChanged<int>? onSelect;
  final VoidCallback? onPowerOnBluetooth;
  final VoidCallback? onToggleScan;
  final ValueChanged<String>? onPairAndConnect;
  final ValueChanged<String>? onConnect;
  final ValueChanged<String>? onDisconnect;
  final ValueChanged<String>? onForget;

  @override
  State<ControllersPage> createState() => _ControllersPageState();
}

class _ControllersPageState extends State<ControllersPage> {
  final _scroll = ScrollController();

  /// One per entry, to bring the selected one into view.
  final _keys = <int, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    if (widget.selectedIndex > 0) _revealAfterFrame(animate: false);
  }

  @override
  void didUpdateWidget(ControllersPage old) {
    super.didUpdateWidget(old);
    if (old.selectedIndex != widget.selectedIndex) _revealAfterFrame();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _revealAfterFrame({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final motion = animate
          ? context.motion
          : const LauncherMotion(enabled: false);
      if (widget.selectedIndex <= 0) {
        _scroll.scrollTo(0, motion: motion);
        return;
      }
      final target = _keys[widget.selectedIndex]?.currentContext;
      if (target == null) return;
      Scrollable.ensureVisible(
        target,
        alignment: .5,
        duration: motion.medium,
        curve: motion.standard,
      );
    });
  }

  String? get _busyAddress => switch (widget.bluetoothState) {
    BluetoothReady(:final busyAddress) => busyAddress,
    _ => null,
  };

  /// A tap does what A does on the entry it hits.
  VoidCallback? _tap(int index, VoidCallback? action) =>
      widget.onSelect == null || action == null
      ? null
      : () {
          widget.onSelect!(index);
          action();
        };

  /// What A does to a Bluetooth device; null while it is busy.
  VoidCallback? _activation(BluetoothDevice device) {
    final address = device.address;
    if (address == _busyAddress) return null;
    final action = device.connected
        ? widget.onDisconnect
        : device.paired
        ? widget.onConnect
        : widget.onPairAndConnect;
    return action == null ? null : () => action(address);
  }

  VoidCallback? _forgetting(BluetoothDevice device) {
    final forget = widget.onForget;
    if (forget == null || device.address == _busyAddress) return null;
    return () => forget(device.address);
  }

  @override
  Widget build(BuildContext context) {
    final items = buildControllersItems(
      devices: widget.devices,
      bluetooth: widget.bluetoothState,
      unmatchedBatteries: widget.unmatchedBatteries,
    );
    final connected = <_Entry<ConnectedControllerItem>>[];
    final bluetooth = <_Entry<BluetoothDeviceItem>>[];
    int? actionIndex;
    for (final (index, item) in items.indexed) {
      switch (item) {
        case ConnectedControllerItem():
          connected.add((index: index, item: item));
        case BluetoothActionItem():
          actionIndex = index;
        case BluetoothDeviceItem():
          bluetooth.add((index: index, item: item));
      }
    }
    final grouped = {
      for (final entry in connected) ...entry.item.detachableBatteries,
    };
    final otherBatteries = [
      for (final battery in widget.unmatchedBatteries)
        if (!grouped.contains(battery)) battery,
    ];
    final focused = items.elementAtOrNull(widget.selectedIndex);

    return LauncherStyleScope.settings(
      child: Builder(
        builder: (context) {
          final style = context.style;
          final controllers = style.controllers;
          final strings = context.launcher.strings;
          final left = _connectedColumn(context, connected, otherBatteries);
          final right = widget.bluetoothState is BluetoothUnavailable
              ? null
              : _bluetoothColumn(context, actionIndex, bluetooth);
          return ColoredBox(
            color: style.colors.background,
            child: SafeArea(
              child: Column(
                children: [
                  SettingsTopBar(
                    title: strings.text('Controllers & Bluetooth'),
                    icon: LucideIcons.gamepad2,
                    fixedStatus: widget.fixedStatus,
                  ),
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) => LauncherScrollbar(
                        controller: _scroll,
                        child: SingleChildScrollView(
                          controller: _scroll,
                          padding: controllers.pagePadding,
                          child: Center(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(
                                maxWidth: controllers.contentMaxWidth,
                              ),
                              child:
                                  constraints.maxWidth >=
                                      controllers.twoColumnsMinWidth
                                  ? Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(child: left),
                                        SizedBox(width: controllers.columnGap),
                                        Expanded(
                                          child: right ?? const SizedBox(),
                                        ),
                                      ],
                                    )
                                  : Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        left,
                                        if (right != null) ...[
                                          SizedBox(
                                            height: controllers.columnGap,
                                          ),
                                          right,
                                        ],
                                      ],
                                    ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  SettingsFooterBar(
                    note: 'Controllers hub · InputPlumber & BlueZ',
                    hints: [
                      for (final (button, label) in controllersHints(
                        focused,
                        widget.bluetoothState,
                      ))
                        (button: button, label: strings.text(label)),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _connectedColumn(
    BuildContext context,
    List<_Entry<ConnectedControllerItem>> connected,
    List<ControllerBattery> otherBatteries,
  ) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    final gap = SizedBox(height: controllers.cardGap);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ConsoleSectionLabel(strings.text('Connected controllers')),
            ),
            if (connected.isNotEmpty)
              Text(
                strings.activeCount(connected.length),
                style: style.text.listCount,
              ),
          ],
        ),
        SizedBox(height: controllers.sectionGap),
        if (widget.errorMessage case final message?) ...[
          _ErrorBanner(message: message),
          gap,
        ],
        if (connected.isEmpty)
          _NoteCard(
            title: strings.text('No controllers detected'),
            strings.text('Connect a controller and refresh the list.'),
          ),
        for (final (position, entry) in connected.indexed) ...[
          if (position > 0) gap,
          _ControllerCard(
            key: _keys.putIfAbsent(entry.index, GlobalKey.new),
            item: entry.item,
            battery: controllerBattery(entry.item, widget.batteries),
            focused: entry.index == widget.selectedIndex,
            onTap: switch (entry.item.bluetooth) {
              final device? => _tap(entry.index, _activation(device)),
              null => _tap(entry.index, () {}),
            },
          ),
        ],
        for (final battery in otherBatteries) ...[
          gap,
          _LooseBatteryCard(battery: battery),
        ],
      ],
    );
  }

  Widget _bluetoothColumn(
    BuildContext context,
    int? actionIndex,
    List<_Entry<BluetoothDeviceItem>> devices,
  ) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    final state = widget.bluetoothState;
    final scanning = state is BluetoothReady && state.scanning;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: ConsoleSectionLabel(strings.text('Bluetooth devices')),
            ),
            if (actionIndex != null)
              KeyedSubtree(
                key: _keys.putIfAbsent(actionIndex, GlobalKey.new),
                child: _SearchButton(
                  key: const Key('bluetooth-action-card'),
                  label: strings.text(
                    state is BluetoothPoweredOff
                        ? 'Turn on Bluetooth'
                        : scanning
                        ? 'Stop searching'
                        : 'Look for devices',
                  ),
                  scanning: scanning,
                  focused: actionIndex == widget.selectedIndex,
                  onTap: _tap(
                    actionIndex,
                    state is BluetoothPoweredOff
                        ? widget.onPowerOnBluetooth
                        : widget.onToggleScan,
                  ),
                ),
              ),
          ],
        ),
        SizedBox(height: controllers.sectionGap),
        switch (state) {
          BluetoothPoweredOff() => _NoteCard(
            strings.text(
              'Bluetooth is off. Turn it on to pair new controllers or headsets.',
            ),
          ),
          BluetoothError(:final message) => _ErrorBanner(
            message: strings.text(message),
          ),
          _ when devices.isEmpty => _NoteCard(
            strings.text(
              scanning
                  ? 'Searching for nearby controllers…'
                  : 'No device yet. Put one in pairing mode, then search.',
            ),
          ),
          _ => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (position, entry) in devices.indexed) ...[
                if (position > 0) SizedBox(height: controllers.deviceGap),
                _BluetoothDeviceCard(
                  key: _keys.putIfAbsent(entry.index, GlobalKey.new),
                  device: entry.item.device,
                  busy: entry.item.device.address == _busyAddress,
                  focused: entry.index == widget.selectedIndex,
                  onTap: _tap(entry.index, _activation(entry.item.device)),
                  onForget: _tap(entry.index, _forgetting(entry.item.device)),
                ),
              ],
            ],
          ),
        },
        SizedBox(height: controllers.sectionGap),
        const Rule(),
        SizedBox(height: controllers.sectionGap),
        Text(
          strings.text(
            'The console sensors (touchpad and gyroscope) are set from the quick menu.',
          ),
          style: style.text.consoleFooterNote,
        ),
      ],
    );
  }
}

/// Buttons of the footer and what they do on [focused] (AppStrings keys).
List<(String, String)> controllersHints(
  ControllersItem? focused,
  BluetoothState bluetooth,
) {
  final ready = bluetooth is BluetoothReady ? bluetooth : null;
  final search = ready?.scanning ?? false
      ? 'Stop searching'
      : 'Look for devices';
  final device = switch (focused) {
    ConnectedControllerItem(:final bluetooth) => bluetooth,
    BluetoothDeviceItem(:final device) => device,
    _ => null,
  };
  final free = device != null && device.address != ready?.busyAddress;
  final activate = switch (focused) {
    BluetoothActionItem() =>
      bluetooth is BluetoothPoweredOff ? 'Turn on Bluetooth' : search,
    _ when !free => null,
    _ when device.connected => 'Disconnect',
    _ when device.paired => 'Connect',
    _ => 'Pair',
  };
  return [
    if (ready != null && focused is! BluetoothActionItem) ('Y', search),
    ('X', free && device.paired ? 'Forget' : 'Refresh'),
    if (activate != null) ('A', activate),
    ('B', 'Back'),
  ];
}

/// Card of the page: focus ring, tap, and the accent when [active].
class _HubCard extends StatelessWidget {
  const _HubCard({
    required this.padding,
    required this.child,
    this.focused = false,
    this.active = false,
    this.onTap,
  });

  final EdgeInsets padding;
  final Widget child;
  final bool focused;
  final bool active;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final decoration = context.style.surfaces.controllerCard(
      focused: focused,
      active: active,
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: context.motion.fast,
        curve: context.motion.standard,
        // The border is drawn inside the card: it takes no room of its own.
        padding: padding
            .subtract(decoration.padding)
            .clamp(EdgeInsets.zero, EdgeInsetsGeometry.infinity),
        decoration: decoration,
        child: child,
      ),
    );
  }
}

class _ControllerCard extends StatelessWidget {
  const _ControllerCard({
    super.key,
    required this.item,
    required this.battery,
    required this.focused,
    this.onTap,
  });

  final ConnectedControllerItem item;
  final ControllerBattery? battery;
  final bool focused;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    final charge = switch (battery) {
      final battery? => chargeLabel(battery, strings),
      null => null,
    };
    final halves = item.detachableBatteries;
    return _HubCard(
      focused: focused,
      onTap: onTap,
      padding: controllers.cardPadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const ControllerIconSquare(outlined: true),
              SizedBox(width: controllers.iconGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.device.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: style.text.controllerName,
                    ),
                    FactsLine(controllerFacts(item, strings)),
                    if (item.children.isNotEmpty)
                      FactsLine([
                        for (final child in item.children)
                          strings.text(child.label),
                      ]),
                    if (item.device.error case final error?)
                      Text(
                        error,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.consoleRowDescription.copyWith(
                          color: style.colors.dangerSoft,
                        ),
                      ),
                  ],
                ),
              ),
              if (charge != null) ...[
                SizedBox(width: controllers.iconGap),
                ChargeFigure(battery!, label: charge),
              ],
            ],
          ),
          if (halves.isNotEmpty) ...[
            SizedBox(height: controllers.cardGap),
            const Rule(),
            SizedBox(height: controllers.cardGap),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, half) in halves.indexed) ...[
                  if (index > 0) SizedBox(width: controllers.halvesGap),
                  Expanded(child: _HalfCharge(battery: half)),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Charge of one half of a detachable controller, as a figure and a bar.
class _HalfCharge extends StatelessWidget {
  const _HalfCharge({required this.battery});

  final ControllerBattery battery;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    final name = strings.text(
      isLeftHalf(battery) ? 'Left controller' : 'Right controller',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                // On its rails, as usual: nothing to add.
                battery.docked ? name : '$name · ${strings.text('Wireless')}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.text.consoleRowDescription,
              ),
            ),
            ChargeFigure(battery, label: chargeLabel(battery, strings) ?? '—'),
          ],
        ),
        SizedBox(height: style.controllers.halfBarGap),
        Container(
          height: surfaces.consoleSliderTrackHeight,
          decoration: surfaces.consoleSliderTrack,
          alignment: Alignment.centerLeft,
          child: battery.level == BatteryLevel.unknown
              ? null
              : FractionallySizedBox(
                  widthFactor: battery.fill.clamp(0, 1),
                  child: DecoratedBox(
                    decoration: surfaces.consoleSliderFill,
                    child: const SizedBox.expand(),
                  ),
                ),
        ),
      ],
    );
  }
}

/// A battery reported by no listed controller.
class _LooseBatteryCard extends StatelessWidget {
  const _LooseBatteryCard({required this.battery});

  final ControllerBattery battery;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    final charge = chargeLabel(battery, strings);
    return _HubCard(
      padding: controllers.cardPadding,
      child: Row(
        children: [
          const ControllerIconSquare(outlined: true),
          SizedBox(width: controllers.iconGap),
          Expanded(
            child: Text(
              battery.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.controllerName,
            ),
          ),
          if (charge != null) ChargeFigure(battery, label: charge),
        ],
      ),
    );
  }
}

class _SearchButton extends StatelessWidget {
  const _SearchButton({
    super.key,
    required this.label,
    required this.scanning,
    required this.focused,
    this.onTap,
  });

  final String label;
  final bool scanning;
  final bool focused;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final color = scanning ? style.colors.accentOn : style.colors.rowLabel;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: context.motion.fast,
        curve: context.motion.standard,
        foregroundDecoration: style.surfaces.controllerSearchRing(
          focused: focused,
        ),
        decoration: style.surfaces.controllerSearch(scanning: scanning),
        padding: controllers.scanPadding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (scanning)
              SizedBox.square(
                dimension: controllers.scanIconSize,
                child: CircularProgressIndicator(
                  strokeWidth: style.surfaces.consoleFocusWidth,
                  color: color,
                ),
              )
            else
              Icon(
                LucideIcons.refreshCw,
                size: controllers.scanIconSize,
                color: color,
              ),
            SizedBox(width: controllers.scanGap),
            Text(
              label,
              style: style.text.compactButtonStrong.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _BluetoothDeviceCard extends StatelessWidget {
  const _BluetoothDeviceCard({
    super.key,
    required this.device,
    required this.busy,
    required this.focused,
    this.onTap,
    this.onForget,
  });

  final BluetoothDevice device;
  final bool busy;
  final bool focused;
  final VoidCallback? onTap;
  final VoidCallback? onForget;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final colors = style.colors;
    final strings = context.launcher.strings;
    final link = busy
        ? strings.text(device.paired ? 'Connecting…' : 'Pairing…')
        : strings.bluetoothLink(
            connected: device.connected,
            paired: device.paired,
          );
    return _HubCard(
      focused: focused,
      active: device.connected,
      onTap: onTap,
      padding: controllers.devicePadding,
      child: Row(
        children: [
          Icon(
            device.isAudio ? LucideIcons.headphones : LucideIcons.bluetooth,
            size: controllers.iconSize,
            color: device.connected ? colors.accent : colors.rowIcon,
          ),
          SizedBox(width: controllers.iconGap),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.name.isEmpty ? device.address : device.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.bluetoothName,
                ),
                FactsLine(
                  [link],
                  first: busy || device.connected ? colors.accent : null,
                  figure: switch (device.batteryPercent) {
                    final percent? => '$percent %',
                    null => null,
                  },
                ),
              ],
            ),
          ),
          SizedBox(width: controllers.iconGap),
          if (busy)
            SizedBox.square(
              dimension: controllers.scanIconSize,
              child: CircularProgressIndicator(
                strokeWidth: style.surfaces.consoleFocusWidth,
                color: colors.accent,
              ),
            )
          else
            DecoratedBox(
              decoration: controllers.pill,
              child: Padding(
                padding: controllers.pillPadding,
                child: Text(
                  strings.text(
                    device.connected
                        ? 'Disconnect'
                        : device.paired
                        ? 'Connect'
                        : 'Pair',
                  ),
                  style: style.text.compactButton,
                ),
              ),
            ),
          if (device.paired) ...[
            SizedBox(width: controllers.deviceActionGap),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onForget,
              child: SizedBox.square(
                dimension: controllers.forgetBox,
                child: Icon(
                  LucideIcons.trash2,
                  size: controllers.forgetIconSize,
                  color: colors.rowIcon,
                  semanticLabel: strings.text('Forget'),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A card that only explains.
class _NoteCard extends StatelessWidget {
  const _NoteCard(this.text, {this.title});

  final String text;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return _HubCard(
      padding: style.controllers.notePadding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title case final title?)
            Text(title, style: style.text.controllerName),
          Text(
            text,
            style: style.text.consoleRowLabel.copyWith(
              color: style.colors.rowDescription,
            ),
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
          Icon(
            LucideIcons.triangleAlert,
            size: controllers.iconSize,
            color: style.colors.dangerSoft,
          ),
          SizedBox(width: controllers.bannerIconGap),
          Expanded(child: Text(message, style: style.text.consoleMessage)),
        ],
      ),
    );
  }
}
