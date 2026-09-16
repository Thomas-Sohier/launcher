import 'package:flutter/material.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/features/controllers/application/controllers_diagnostics_provider.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';

TextStyle _sharedText(
  LauncherTheme theme,
  TextStyle? base,
  double scale,
  Color color, {
  FontWeight? weight,
  double? letterSpacing,
}) {
  final style = base ?? theme.material.textTheme.bodyMedium!;
  return style.copyWith(
    color: color,
    fontSize: (style.fontSize ?? 16) * scale,
    fontWeight: weight ?? style.fontWeight,
    letterSpacing: letterSpacing ?? style.letterSpacing,
  );
}

/// Vue de gestion des manettes. Les données et les actions sont injectées par
/// [ControllersContainer], ce qui garde cette page facile à prévisualiser.
class ControllersPage extends StatelessWidget {
  const ControllersPage({
    super.key,
    required this.devices,
    required this.theme,
    this.strings = const AppStrings('en'),
    this.onBack,
    this.onSelect,
    this.onTestDevice,
    this.onCloseTest,
    this.selectedIndex = 0,
    this.testingDevicePath,
    this.inputStates = const {},
    this.learningGuide = false,
    this.onLearnGuide,
    this.onCancelLearn,
    this.errorMessage,
  });

  final List<InputDeviceInfo> devices;
  final LauncherTheme theme;
  final AppStrings strings;
  final VoidCallback? onBack;
  final ValueChanged<int>? onSelect;
  final ValueChanged<int>? onTestDevice;
  final VoidCallback? onCloseTest;
  final int selectedIndex;
  final String? testingDevicePath;
  final Map<String, ControllerInputSnapshot> inputStates;
  final bool learningGuide;
  final VoidCallback? onLearnGuide;
  final VoidCallback? onCancelLearn;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = (constraints.maxHeight / 1080).clamp(.72, 1.35);
        return ColoredBox(
          color: const Color(0xFF15171B),
          child: SafeArea(
            child: Column(
              children: [
                _Header(theme: theme, strings: strings, scale: scale),
                Expanded(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      52 * scale,
                      34 * scale,
                      52 * scale,
                      28 * scale,
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1200),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _Intro(theme: theme, strings: strings, scale: scale),
                          if (errorMessage != null) ...[
                            SizedBox(height: 22 * scale),
                            _ErrorBanner(
                              message: errorMessage!,
                              theme: theme,
                              scale: scale,
                            ),
                          ],
                          SizedBox(height: 28 * scale),
                          if (devices.isEmpty)
                            _EmptyState(
                              theme: theme,
                              strings: strings,
                              scale: scale,
                            )
                          else
                            ...devices.indexed.expand((entry) {
                              final device = entry.$2;
                              final selected = entry.$1 == selectedIndex;
                              final card = <Widget>[
                                Padding(
                                  padding: EdgeInsets.only(bottom: 12 * scale),
                                  child: _DeviceCard(
                                    device: device,
                                    theme: theme,
                                    strings: strings,
                                    scale: scale,
                                    selected: selected,
                                    onTap:
                                        onSelect == null && onTestDevice == null
                                        ? null
                                        : () {
                                            onSelect?.call(entry.$1);
                                            onTestDevice?.call(entry.$1);
                                          },
                                  ),
                                ),
                              ];
                              if (testingDevicePath == device.eventPath) {
                                card.add(
                                  _TestPanel(
                                    device: device,
                                    snapshot:
                                        inputStates[device.eventPath] ??
                                        const ControllerInputSnapshot(),
                                    theme: theme,
                                    strings: strings,
                                    scale: scale,
                                    onClose: onCloseTest,
                                    learningGuide: learningGuide,
                                    onLearnGuide: onLearnGuide,
                                    onCancelLearn: onCancelLearn,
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
                  theme: theme,
                  strings: strings,
                  scale: scale,
                  testing: testingDevicePath != null,
                  learning: learningGuide,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.theme,
    required this.strings,
    required this.scale,
  });
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 92 * scale,
      padding: EdgeInsets.symmetric(horizontal: 48 * scale),
      decoration: const BoxDecoration(
        color: Color(0xFF202228),
        border: Border(bottom: BorderSide(color: Color(0xFF44474D))),
      ),
      child: Row(
        children: [
          Container(
            width: 46 * scale,
            height: 46 * scale,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: theme.accent,
              boxShadow: [
                BoxShadow(
                  color: theme.accent.withValues(alpha: .25),
                  blurRadius: 14 * scale,
                ),
              ],
            ),
            child: Icon(
              Icons.sports_esports,
              color: const Color(0xFF111318),
              size: 27 * scale,
            ),
          ),
          SizedBox(width: 18 * scale),
          Text(
            strings.text('Controllers'),
            style: _sharedText(
              theme,
              theme.material.textTheme.displaySmall,
              scale,
              theme.onSurface,
              weight: FontWeight.w400,
            ),
          ),
          const Spacer(),
          Text(
            'switch launcher',
            style: _sharedText(
              theme,
              theme.material.textTheme.bodyMedium,
              scale,
              theme.muted,
              letterSpacing: .7,
            ),
          ),
        ],
      ),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({
    required this.theme,
    required this.strings,
    required this.scale,
  });
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.usb, color: theme.accent, size: 38 * scale),
        SizedBox(width: 18 * scale),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                strings.text('Connected controllers'),
                style: _sharedText(
                  theme,
                  theme.material.textTheme.headlineSmall,
                  scale,
                  theme.onSurface,
                  weight: FontWeight.w600,
                ),
              ),
              SizedBox(height: 5 * scale),
              Text(
                strings.controllerHelp,
                style: _sharedText(
                  theme,
                  theme.material.textTheme.bodyLarge,
                  scale,
                  theme.muted,
                ),
              ),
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
    required this.theme,
    required this.strings,
    required this.scale,
    this.onTap,
    this.selected = false,
  });
  final InputDeviceInfo device;
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFF202228),
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: 24 * scale,
            vertical: 16 * scale,
          ),
          decoration: BoxDecoration(
            border: Border.all(
              color: selected ? theme.accent : const Color(0xFF393C42),
              width: selected ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(
            children: [
              Container(
                width: 48 * scale,
                height: 48 * scale,
                decoration: BoxDecoration(
                  color: theme.accent.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Icon(
                  Icons.sports_esports_outlined,
                  color: theme.accent,
                  size: 29 * scale,
                ),
              ),
              SizedBox(width: 20 * scale),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      device.name,
                      overflow: TextOverflow.ellipsis,
                      style: _sharedText(
                        theme,
                        theme.material.textTheme.titleLarge,
                        scale,
                        theme.onSurface,
                        weight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(height: 5 * scale),
                    Text(
                      device.eventPath,
                      overflow: TextOverflow.ellipsis,
                      style: _sharedText(
                        theme,
                        theme.material.textTheme.bodyMedium,
                        scale,
                        theme.muted,
                      ).copyWith(fontFamily: 'monospace'),
                    ),
                    if (device.lastActivity != null)
                      Text(
                        '${strings.text('Last activity')}: ${device.lastActivity!.toLocal().toIso8601String().substring(11, 19)}',
                        style: _sharedText(
                          theme,
                          theme.material.textTheme.bodyMedium,
                          scale,
                          theme.muted,
                        ),
                      ),
                    if (device.error != null)
                      Text(
                        device.error!,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _sharedText(
                          theme,
                          theme.material.textTheme.bodyMedium,
                          scale,
                          const Color(0xFFFF8A96),
                        ),
                      ),
                  ],
                ),
              ),
              _Status(
                device: device,
                theme: theme,
                strings: strings,
                scale: scale,
              ),
              SizedBox(width: 16 * scale),
              Icon(
                Icons.chevron_right,
                color: selected ? theme.accent : theme.muted,
                size: 28 * scale,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status({
    required this.device,
    required this.theme,
    required this.strings,
    required this.scale,
  });
  final InputDeviceInfo device;
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final connected = device.status == InputDeviceStatus.connected;
    final color = connected ? const Color(0xFF35D598) : const Color(0xFFFF8A96);
    final label = switch (device.status) {
      InputDeviceStatus.connected => strings.text('Connected'),
      InputDeviceStatus.disconnected => strings.text('Disconnected'),
      InputDeviceStatus.unavailable => strings.text('Unavailable'),
    };
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: .14),
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: color.withValues(alpha: .5)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: 14 * scale,
          vertical: 8 * scale,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, color: color, size: 10),
            SizedBox(width: 8 * scale),
            Text(
              label,
              style: _sharedText(
                theme,
                theme.material.textTheme.bodyMedium,
                scale,
                connected ? const Color(0xFF8FF0C3) : color,
                weight: FontWeight.w600,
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
    required this.theme,
    required this.strings,
    required this.scale,
    this.onClose,
    this.learningGuide = false,
    this.onLearnGuide,
    this.onCancelLearn,
  });

  final InputDeviceInfo device;
  final ControllerInputSnapshot snapshot;
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;
  final VoidCallback? onClose;
  final bool learningGuide;
  final VoidCallback? onLearnGuide;
  final VoidCallback? onCancelLearn;

  @override
  Widget build(BuildContext context) {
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
      margin: EdgeInsets.only(bottom: 12 * scale),
      padding: EdgeInsets.all(22 * scale),
      decoration: BoxDecoration(
        color: const Color(0xFF292C31),
        border: Border.all(color: theme.accent.withValues(alpha: .55)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.monitor_heart_outlined,
                color: theme.accent,
                size: 25 * scale,
              ),
              SizedBox(width: 12 * scale),
              Expanded(
                child: Text(
                  strings.text('Input test'),
                  style: _sharedText(
                    theme,
                    theme.material.textTheme.titleLarge,
                    scale,
                    theme.onSurface,
                    weight: FontWeight.w600,
                  ),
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
            SizedBox(height: 10 * scale),
            Container(
              width: double.infinity,
              padding: EdgeInsets.all(12 * scale),
              color: theme.accent.withValues(alpha: .12),
              child: Row(
                children: [
                  Icon(Icons.radio_button_checked, color: theme.accent),
                  SizedBox(width: 10 * scale),
                  Expanded(
                    child: Text(
                      strings.text('Press the Guide button now.'),
                      style: _sharedText(
                        theme,
                        theme.material.textTheme.bodyLarge,
                        scale,
                        theme.onSurface,
                      ),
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
          SizedBox(height: 14 * scale),
          Wrap(
            spacing: 8 * scale,
            runSpacing: 8 * scale,
            children: buttons.entries
                .map(
                  (button) => _ButtonIndicator(
                    label: button.value,
                    pressed: snapshot.buttons.contains(button.key),
                    theme: theme,
                    scale: scale,
                  ),
                )
                .toList(),
          ),
          SizedBox(height: 20 * scale),
          if (!learningGuide && onLearnGuide != null)
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('reassign-guide-button'),
                onPressed: onLearnGuide,
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: Text(strings.text('Reassign Guide button')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.accent,
                  side: BorderSide(color: theme.accent.withValues(alpha: .7)),
                ),
              ),
            ),
          if (!learningGuide) SizedBox(height: 16 * scale),
          Row(
            children: [
              _StickIndicator(
                label: strings.text('Left stick'),
                x: snapshot.axes[0] ?? 0,
                y: snapshot.axes[1] ?? 0,
                invertY: device.eventPath.startsWith('xinput://'),
                theme: theme,
                scale: scale,
              ),
              SizedBox(width: 28 * scale),
              _StickIndicator(
                label: strings.text('Right stick'),
                x: snapshot.axes[3] ?? 0,
                y: snapshot.axes[4] ?? 0,
                invertY: device.eventPath.startsWith('xinput://'),
                theme: theme,
                scale: scale,
              ),
              const Spacer(),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    snapshot.guideDetected
                        ? strings.text('Guide button detected')
                        : strings.text('Guide button not detected'),
                    style: TextStyle(
                      color: snapshot.guideDetected
                          ? const Color(0xFF8FF0C3)
                          : theme.muted,
                      fontSize: 18 * scale,
                    ),
                  ),
                  SizedBox(height: 6 * scale),
                  Text(
                    snapshot.lastActivity == null
                        ? strings.text('No activity yet')
                        : '${strings.text('Last activity')}: ${snapshot.lastActivity!.toLocal().toIso8601String().substring(11, 19)}',
                    style: _sharedText(
                      theme,
                      theme.material.textTheme.bodyMedium,
                      scale,
                      theme.muted,
                    ),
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
  const _ButtonIndicator({
    required this.label,
    required this.pressed,
    required this.theme,
    required this.scale,
  });
  final String label;
  final bool pressed;
  final LauncherTheme theme;
  final double scale;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 100),
    width: 40 * scale,
    height: 34 * scale,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: pressed ? theme.accent : const Color(0xFF202228),
      border: Border.all(color: pressed ? theme.accent : theme.muted),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Text(
      label,
      style: _sharedText(
        theme,
        theme.material.textTheme.bodyMedium,
        scale,
        pressed ? const Color(0xFF111318) : theme.onSurface,
        weight: FontWeight.w700,
      ),
    ),
  );
}

class _StickIndicator extends StatelessWidget {
  const _StickIndicator({
    required this.label,
    required this.x,
    required this.y,
    this.invertY = false,
    required this.theme,
    required this.scale,
  });
  final String label;
  final int x;
  final int y;

  /// XInput reports positive Y upwards, while Flutter Alignment places
  /// positive Y downwards. Linux evdev values are kept unchanged.
  final bool invertY;
  final LauncherTheme theme;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final dx = (x / 32767).clamp(-1.0, 1.0);
    final dy = ((invertY ? -y : y) / 32767).clamp(-1.0, 1.0);
    return Column(
      children: [
        Text(
          label,
          style: _sharedText(
            theme,
            theme.material.textTheme.bodyMedium,
            scale,
            theme.muted,
          ),
        ),
        SizedBox(height: 6 * scale),
        Container(
          width: 92 * scale,
          height: 92 * scale,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF202228),
            border: Border.all(color: const Color(0xFF45484E)),
          ),
          child: Stack(
            children: [
              Center(
                child: Container(
                  width: 1,
                  height: 78 * scale,
                  color: const Color(0xFF34373C),
                ),
              ),
              Center(
                child: Container(
                  width: 78 * scale,
                  height: 1,
                  color: const Color(0xFF34373C),
                ),
              ),
              Align(
                alignment: Alignment(dx, dy),
                child: Container(
                  width: 20 * scale,
                  height: 20 * scale,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: theme.accent,
                  ),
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
  const _EmptyState({
    required this.theme,
    required this.strings,
    required this.scale,
  });
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(vertical: 64 * scale, horizontal: 24 * scale),
    decoration: BoxDecoration(
      color: const Color(0xFF202228),
      border: Border.all(color: const Color(0xFF393C42)),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Column(
      children: [
        Icon(Icons.gamepad_outlined, color: theme.muted, size: 64 * scale),
        SizedBox(height: 18 * scale),
        Text(
          strings.text('No controllers detected'),
          style: _sharedText(
            theme,
            theme.material.textTheme.titleLarge,
            scale,
            theme.onSurface,
            weight: FontWeight.w600,
          ),
        ),
        SizedBox(height: 8 * scale),
        Text(
          strings.text('Connect a controller and refresh the list.'),
          textAlign: TextAlign.center,
          style: _sharedText(
            theme,
            theme.material.textTheme.bodyLarge,
            scale,
            theme.muted,
          ),
        ),
      ],
    ),
  );
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({
    required this.message,
    required this.theme,
    required this.scale,
  });
  final String message;
  final LauncherTheme theme;
  final double scale;

  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.all(16 * scale),
    decoration: BoxDecoration(
      color: const Color(0xFFFF5C6C).withValues(alpha: .12),
      border: Border.all(color: const Color(0xFFFF5C6C).withValues(alpha: .5)),
      borderRadius: BorderRadius.circular(4),
    ),
    child: Row(
      children: [
        const Icon(Icons.warning_amber_rounded, color: Color(0xFFFF8A96)),
        SizedBox(width: 12 * scale),
        Expanded(
          child: Text(
            message,
            style: _sharedText(
              theme,
              theme.material.textTheme.bodyLarge,
              scale,
              theme.onSurface,
            ),
          ),
        ),
      ],
    ),
  );
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.theme,
    required this.strings,
    required this.scale,
    required this.testing,
    required this.learning,
  });
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;
  final bool testing;
  final bool learning;

  @override
  Widget build(BuildContext context) => ControllerHintBar(
    theme: theme,
    unit: scale,
    children: [
      ControllerHint(
        button: 'X',
        label: strings.text('Refresh'),
        theme: theme,
        unit: scale,
      ),
      SizedBox(width: theme.settings.footerHintGap * scale),
      ControllerHint(
        button: 'A',
        label: strings.text(testing ? 'Reassign Guide button' : 'Test inputs'),
        theme: theme,
        unit: scale,
      ),
      SizedBox(width: theme.settings.footerHintGap * scale),
      ControllerHint(
        button: testing ? '−' : 'B',
        label: strings.text(learning ? 'Cancel' : (testing ? 'Close' : 'Back')),
        theme: theme,
        unit: scale,
      ),
    ],
  );
}
