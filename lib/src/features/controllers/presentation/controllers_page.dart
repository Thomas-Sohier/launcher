import 'package:launcher_input/launcher_input.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/features/controllers/models/controller_battery.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/widgets/controller_battery_glyph.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

/// Fournit au `builder` le snapshot d'entrées de la manette [eventPath].
typedef ControllerInputBuilder =
    Widget Function(
      String eventPath,
      Widget Function(ControllerInputSnapshot snapshot) builder,
    );

/// Vue de gestion des manettes. Les données et les actions sont injectées par
/// [ControllersContainer], ce qui garde cette page facile à prévisualiser.
class ControllersPage extends StatelessWidget {
  const ControllersPage({
    super.key,
    required this.devices,
    this.onBack,
    this.onSelect,
    this.onTestDevice,
    this.onCloseTest,
    this.selectedIndex = 0,
    this.testingDevicePath,
    this.inputStates = const {},
    this.inputBuilder,
    this.batteries = const {},
    this.learningGuide = false,
    this.onLearnGuide,
    this.onCancelLearn,
    this.errorMessage,
  });

  final List<InputDeviceInfo> devices;
  final VoidCallback? onBack;
  final ValueChanged<int>? onSelect;
  final ValueChanged<int>? onTestDevice;
  final VoidCallback? onCloseTest;
  final int selectedIndex;
  final String? testingDevicePath;
  final Map<String, ControllerInputSnapshot> inputStates;

  /// Si fourni, construit le panneau de test à partir d'un abonnement propre à
  /// la manette (voir [ControllerInputBuilder]) au lieu de [inputStates].
  final ControllerInputBuilder? inputBuilder;

  /// Battery of each controller that reports one, by input device path.
  final Map<String, ControllerBattery> batteries;
  final bool learningGuide;
  final VoidCallback? onLearnGuide;
  final VoidCallback? onCancelLearn;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    return LauncherStyleScope.settings(
      child: Builder(
        builder: (context) {
          final style = context.style;
          final controllers = style.controllers;
          return ColoredBox(
            color: style.colors.background,
            child: SafeArea(
              child: Column(
                children: [
                  const _Header(),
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
                            const _Intro(),
                            if (errorMessage != null) ...[
                              SizedBox(height: controllers.bannerGap),
                              _ErrorBanner(message: errorMessage!),
                            ],
                            SizedBox(height: controllers.sectionGap),
                            if (devices.isEmpty)
                              const _EmptyState()
                            else
                              ...devices.indexed.expand((entry) {
                                final device = entry.$2;
                                final selected = entry.$1 == selectedIndex;
                                final card = <Widget>[
                                  Padding(
                                    padding: EdgeInsets.only(
                                      bottom: controllers.cardGap,
                                    ),
                                    child: _DeviceCard(
                                      device: device,
                                      battery: batteries[device.eventPath],
                                      selected: selected,
                                      onTap:
                                          onSelect == null &&
                                              onTestDevice == null
                                          ? null
                                          : () {
                                              onSelect?.call(entry.$1);
                                              onTestDevice?.call(entry.$1);
                                            },
                                    ),
                                  ),
                                ];
                                if (testingDevicePath == device.eventPath) {
                                  Widget panel(
                                    ControllerInputSnapshot snapshot,
                                  ) => _TestPanel(
                                    device: device,
                                    snapshot: snapshot,
                                    onClose: onCloseTest,
                                    learningGuide: learningGuide,
                                    onLearnGuide: onLearnGuide,
                                    onCancelLearn: onCancelLearn,
                                  );
                                  card.add(
                                    inputBuilder != null
                                        ? inputBuilder!(device.eventPath, panel)
                                        : panel(
                                            inputStates[device.eventPath] ??
                                                const ControllerInputSnapshot(),
                                          ),
                                  );
                                }
                                return card;
                              }),
                          ],
                        ),
                      ),
                    ),
                  ),
                  _Footer(
                    testing: testingDevicePath != null,
                    learning: learningGuide,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final settings = style.settings;
    return Container(
      height: settings.headerHeight,
      margin: settings.barMargin,
      padding: settings.headerPadding,
      decoration: style.surfaces.headerBar,
      child: Row(
        children: [
          Icon(
            Icons.sports_esports_outlined,
            color: style.colors.onSurface,
            size: settings.headerIconSize,
          ),
          SizedBox(width: settings.headerGap),
          Text(
            context.launcher.strings.text('Controllers'),
            style: style.text.screenTitle,
          ),
        ],
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro();

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    return Row(
      children: [
        Icon(
          Icons.usb,
          color: style.colors.accent,
          size: controllers.introIconSize,
        ),
        SizedBox(width: controllers.introIconGap),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.text('Connected controllers'),
                style: style.text.dialogTitle,
              ),
              SizedBox(height: controllers.introTitleGap),
              Text(strings.controllerHelp, style: style.text.bodyMuted),
            ],
          ),
        ),
      ],
    );
  }
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    this.battery,
    this.onTap,
    this.selected = false,
  });
  final InputDeviceInfo device;
  final ControllerBattery? battery;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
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
                      Text(
                        device.name,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.menuItem,
                      ),
                      SizedBox(height: controllers.cardTextGap),
                      Text(
                        device.eventPath,
                        overflow: TextOverflow.ellipsis,
                        style: style.text.captionMono,
                      ),
                      if (device.lastActivity != null)
                        Text(
                          '${strings.text('Last activity')}: ${device.lastActivity!.toLocal().toIso8601String().substring(11, 19)}',
                          style: style.text.caption,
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
                ],
                _Status(device: device),
                SizedBox(width: controllers.cardStatusGap),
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

class _Status extends StatelessWidget {
  const _Status({required this.device});
  final InputDeviceInfo device;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    final connected = device.status == InputDeviceStatus.connected;
    final tone = controllers.statusTone(connected: connected);
    final label = switch (device.status) {
      InputDeviceStatus.connected => strings.text('Connected'),
      InputDeviceStatus.disconnected => strings.text('Disconnected'),
      InputDeviceStatus.unavailable => strings.text('Unavailable'),
    };
    return DecoratedBox(
      decoration: controllers.statusChip(tone),
      child: Padding(
        padding: controllers.statusPadding,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, color: tone, size: controllers.statusDotSize),
            SizedBox(width: controllers.statusDotGap),
            Text(
              label,
              style: style.text.chipLabel.copyWith(
                color: controllers.statusLabel(connected: connected),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TestPanel extends StatelessWidget {
  const _TestPanel({
    required this.device,
    required this.snapshot,
    this.onClose,
    this.learningGuide = false,
    this.onLearnGuide,
    this.onCancelLearn,
  });

  final InputDeviceInfo device;
  final ControllerInputSnapshot snapshot;
  final VoidCallback? onClose;
  final bool learningGuide;
  final VoidCallback? onLearnGuide;
  final VoidCallback? onCancelLearn;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final strings = context.launcher.strings;
    final buttons = <int, String>{
      GamepadCode.btnSouth: 'A',
      GamepadCode.btnEast: 'B',
      GamepadCode.btnWest: 'X',
      GamepadCode.btnNorth: 'Y',
      GamepadCode.btnTl: 'L',
      GamepadCode.btnTr: 'R',
      GamepadCode.btnStart: '+',
      GamepadCode.btnSelect: '−',
    };
    return Container(
      margin: controllers.testMargin,
      padding: controllers.testPadding,
      decoration: controllers.testPanel,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.monitor_heart_outlined,
                color: style.colors.accent,
                size: controllers.testIconSize,
              ),
              SizedBox(width: controllers.testIconGap),
              Expanded(
                child: Text(
                  strings.text('Input test'),
                  style: style.text.menuItem,
                ),
              ),
              if (onClose != null)
                IconButton(
                  onPressed: onClose,
                  tooltip: strings.text('Close'),
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
          if (learningGuide) ...[
            SizedBox(height: controllers.learnBannerGap),
            Container(
              width: double.infinity,
              padding: controllers.learnBannerPadding,
              color: controllers.learnBannerColor,
              child: Row(
                children: [
                  Icon(Icons.radio_button_checked, color: style.colors.accent),
                  SizedBox(width: controllers.learnBannerIconGap),
                  Expanded(
                    child: Text(
                      strings.text('Press the Guide button now.'),
                      style: style.text.body,
                    ),
                  ),
                  TextButton(
                    onPressed: onCancelLearn,
                    child: Text(strings.text('Cancel')),
                  ),
                ],
              ),
            ),
          ],
          SizedBox(height: controllers.buttonsGap),
          Wrap(
            spacing: controllers.buttonSpacing,
            runSpacing: controllers.buttonSpacing,
            children: buttons.entries
                .map(
                  (button) => _ButtonIndicator(
                    label: button.value,
                    pressed: snapshot.buttons.contains(button.key),
                  ),
                )
                .toList(),
          ),
          SizedBox(height: controllers.reassignGap),
          if (!learningGuide && onLearnGuide != null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('reassign-guide-button'),
                onPressed: onLearnGuide,
                icon: Icon(
                  Icons.edit_outlined,
                  size: controllers.reassignIconSize,
                ),
                label: Text(strings.text('Reassign Guide button')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: style.colors.accent,
                  side: controllers.reassignSide,
                ),
              ),
            ),
          if (!learningGuide) SizedBox(height: controllers.sticksGap),
          Row(
            children: [
              _StickIndicator(
                label: strings.text('Left stick'),
                x: snapshot.axes[0] ?? 0,
                y: snapshot.axes[1] ?? 0,
                invertY: device.eventPath.startsWith('xinput://'),
              ),
              SizedBox(width: controllers.stickSpacing),
              _StickIndicator(
                label: strings.text('Right stick'),
                x: snapshot.axes[3] ?? 0,
                y: snapshot.axes[4] ?? 0,
                invertY: device.eventPath.startsWith('xinput://'),
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    snapshot.guideDetected
                        ? strings.text('Guide button detected')
                        : strings.text('Guide button not detected'),
                    style: style.text.status.copyWith(
                      color: controllers.guideDetected(
                        detected: snapshot.guideDetected,
                      ),
                    ),
                  ),
                  SizedBox(height: controllers.statusLineGap),
                  Text(
                    snapshot.lastActivity == null
                        ? strings.text('No activity yet')
                        : '${strings.text('Last activity')}: ${snapshot.lastActivity!.toLocal().toIso8601String().substring(11, 19)}',
                    style: style.text.caption,
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ButtonIndicator extends StatelessWidget {
  const _ButtonIndicator({required this.label, required this.pressed});
  final String label;
  final bool pressed;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    return AnimatedContainer(
      duration: controllers.indicatorAnimation,
      width: controllers.keyWidth,
      height: controllers.keyHeight,
      alignment: Alignment.center,
      decoration: controllers.keyCap(pressed: pressed),
      child: Text(
        label,
        style: style.text.keyLabel.copyWith(
          color: controllers.keyLabel(pressed: pressed),
        ),
      ),
    );
  }
}

class _StickIndicator extends StatelessWidget {
  const _StickIndicator({
    required this.label,
    required this.x,
    required this.y,
    this.invertY = false,
  });
  final String label;
  final int x;
  final int y;

  /// XInput reports positive Y upwards, while Flutter Alignment places
  /// positive Y downwards. Linux evdev values are kept unchanged.
  final bool invertY;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final controllers = style.controllers;
    final dx = (x / 32767).clamp(-1.0, 1.0);
    final dy = ((invertY ? -y : y) / 32767).clamp(-1.0, 1.0);
    return Column(
      children: [
        Text(label, style: style.text.caption),
        SizedBox(height: controllers.stickLabelGap),
        Container(
          width: controllers.stickSize,
          height: controllers.stickSize,
          decoration: controllers.stickPad,
          child: Stack(
            children: [
              Center(
                child: Container(
                  width: controllers.stickCrossWidth,
                  height: controllers.stickCrossLength,
                  color: style.colors.dividerSoft,
                ),
              ),
              Center(
                child: Container(
                  width: controllers.stickCrossLength,
                  height: controllers.stickCrossWidth,
                  color: style.colors.dividerSoft,
                ),
              ),
              Align(
                alignment: Alignment(dx, dy),
                child: Container(
                  width: controllers.stickKnobSize,
                  height: controllers.stickKnobSize,
                  decoration: controllers.stickKnob,
                ),
              ),
            ],
          ),
        ),
      ],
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
  const _Footer({required this.testing, required this.learning});
  final bool testing;
  final bool learning;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    final gap = SizedBox(width: context.style.settings.footerHintGap);
    return ControllerHintBar(
      children: [
        ControllerHint(button: 'X', label: strings.text('Refresh')),
        gap,
        ControllerHint(
          button: 'A',
          label: strings.text(
            testing ? 'Reassign Guide button' : 'Test inputs',
          ),
        ),
        gap,
        ControllerHint(
          button: testing ? '−' : 'B',
          label: strings.text(
            learning ? 'Cancel' : (testing ? 'Close' : 'Back'),
          ),
        ),
      ],
    );
  }
}
