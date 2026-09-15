import 'package:flutter/material.dart';
import 'package:launcher_input/launcher_input.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

/// Vue de gestion des manettes. Les données et les actions sont injectées par
/// [ControllersContainer], ce qui garde cette page facile à prévisualiser.
class ControllersPage extends StatelessWidget {
  const ControllersPage({
    super.key,
    required this.devices,
    required this.theme,
    this.strings = const AppStrings('en'),
    this.onRefresh,
    this.onBack,
    this.onSelect,
    this.selectedIndex = 0,
    this.errorMessage,
  });

  final List<InputDeviceInfo> devices;
  final LauncherTheme theme;
  final AppStrings strings;
  final VoidCallback? onRefresh;
  final VoidCallback? onBack;
  final ValueChanged<int>? onSelect;
  final int selectedIndex;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, constraints) {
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
                      52 * scale, 34 * scale, 52 * scale, 28 * scale),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1200),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Intro(
                          theme: theme,
                          strings: strings,
                          scale: scale,
                          onRefresh: onRefresh,
                        ),
                        if (errorMessage != null) ...[
                          SizedBox(height: 22 * scale),
                          _ErrorBanner(
                              message: errorMessage!,
                              theme: theme,
                              scale: scale),
                        ],
                        SizedBox(height: 28 * scale),
                        if (devices.isEmpty)
                          _EmptyState(
                              theme: theme, strings: strings, scale: scale)
                        else
                          ...devices.indexed.map((entry) => Padding(
                                padding: EdgeInsets.only(bottom: 12 * scale),
                                child: _DeviceCard(
                                  device: entry.$2,
                                  theme: theme,
                                  strings: strings,
                                  scale: scale,
                                  selected: entry.$1 == selectedIndex,
                                  onTap: onSelect == null
                                      ? null
                                      : () => onSelect!(entry.$1),
                                ),
                              )),
                      ],
                    ),
                  ),
                ),
              ),
              _Footer(theme: theme, strings: strings, scale: scale),
            ],
          ),
        ),
      );
    });
  }
}

class _Header extends StatelessWidget {
  const _Header(
      {required this.theme, required this.strings, required this.scale});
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
      child: Row(children: [
        Container(
          width: 46 * scale,
          height: 46 * scale,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: theme.accent,
            boxShadow: [
              BoxShadow(
                  color: theme.accent.withValues(alpha: .25),
                  blurRadius: 14 * scale)
            ],
          ),
          child: Icon(Icons.sports_esports,
              color: const Color(0xFF111318), size: 27 * scale),
        ),
        SizedBox(width: 18 * scale),
        Text(strings.text('Controllers'),
            style: TextStyle(
                color: theme.onSurface,
                fontSize: 30 * scale,
                fontWeight: FontWeight.w400)),
        const Spacer(),
        Text('switch launcher',
            style: TextStyle(
                color: theme.muted, fontSize: 15 * scale, letterSpacing: .7)),
      ]),
    );
  }
}

class _Intro extends StatelessWidget {
  const _Intro({
    required this.theme,
    required this.strings,
    required this.scale,
    this.onRefresh,
  });
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Icon(Icons.usb, color: theme.accent, size: 38 * scale),
      SizedBox(width: 18 * scale),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(strings.text('Connected controllers'),
              style: TextStyle(
                  color: theme.onSurface,
                  fontSize: 27 * scale,
                  fontWeight: FontWeight.w600)),
          SizedBox(height: 5 * scale),
          Text(strings.controllerHelp,
              style: TextStyle(color: theme.muted, fontSize: 16 * scale)),
        ]),
      ),
      if (onRefresh != null)
        FilledButton.icon(
          onPressed: onRefresh,
          icon: const Icon(Icons.refresh),
          label: Text(strings.text('Refresh now')),
          style: FilledButton.styleFrom(
            backgroundColor: theme.accent,
            foregroundColor: const Color(0xFF111318),
            padding: EdgeInsets.symmetric(
                horizontal: 18 * scale, vertical: 14 * scale),
          ),
        ),
    ]);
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
              horizontal: 24 * scale, vertical: 16 * scale),
          decoration: BoxDecoration(
            border: Border.all(
              color: selected ? theme.accent : const Color(0xFF393C42),
              width: selected ? 2 : 1,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Row(children: [
            Container(
              width: 48 * scale,
              height: 48 * scale,
              decoration: BoxDecoration(
                color: theme.accent.withValues(alpha: .14),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Icon(Icons.sports_esports_outlined,
                  color: theme.accent, size: 29 * scale),
            ),
            SizedBox(width: 20 * scale),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(device.name,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: theme.onSurface,
                            fontSize: 21 * scale,
                            fontWeight: FontWeight.w600)),
                    SizedBox(height: 5 * scale),
                    Text(device.eventPath,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: theme.muted,
                            fontSize: 16 * scale,
                            fontFamily: 'monospace')),
                  ]),
            ),
            _Status(theme: theme, strings: strings, scale: scale),
          ]),
        ),
      ),
    );
  }
}

class _Status extends StatelessWidget {
  const _Status(
      {required this.theme, required this.strings, required this.scale});
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF35D598).withValues(alpha: .14),
          borderRadius: BorderRadius.circular(3),
          border:
              Border.all(color: const Color(0xFF35D598).withValues(alpha: .5)),
        ),
        child: Padding(
          padding:
              EdgeInsets.symmetric(horizontal: 14 * scale, vertical: 8 * scale),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.circle, color: Color(0xFF35D598), size: 10),
            SizedBox(width: 8 * scale),
            Text(strings.text('Connected'),
                style: TextStyle(
                    color: const Color(0xFF8FF0C3),
                    fontSize: 15 * scale,
                    fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState(
      {required this.theme, required this.strings, required this.scale});
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;

  @override
  Widget build(BuildContext context) => Container(
        padding:
            EdgeInsets.symmetric(vertical: 64 * scale, horizontal: 24 * scale),
        decoration: BoxDecoration(
          color: const Color(0xFF202228),
          border: Border.all(color: const Color(0xFF393C42)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Column(children: [
          Icon(Icons.gamepad_outlined, color: theme.muted, size: 64 * scale),
          SizedBox(height: 18 * scale),
          Text(strings.text('No controllers detected'),
              style: TextStyle(
                  color: theme.onSurface,
                  fontSize: 23 * scale,
                  fontWeight: FontWeight.w600)),
          SizedBox(height: 8 * scale),
          Text(strings.text('Connect a controller and refresh the list.'),
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.muted, fontSize: 16 * scale)),
        ]),
      );
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner(
      {required this.message, required this.theme, required this.scale});
  final String message;
  final LauncherTheme theme;
  final double scale;

  @override
  Widget build(BuildContext context) => Container(
        padding: EdgeInsets.all(16 * scale),
        decoration: BoxDecoration(
          color: const Color(0xFFFF5C6C).withValues(alpha: .12),
          border:
              Border.all(color: const Color(0xFFFF5C6C).withValues(alpha: .5)),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded, color: Color(0xFFFF8A96)),
          SizedBox(width: 12 * scale),
          Expanded(
              child: Text(message,
                  style:
                      TextStyle(color: theme.onSurface, fontSize: 16 * scale))),
        ]),
      );
}

class _Footer extends StatelessWidget {
  const _Footer(
      {required this.theme, required this.strings, required this.scale});
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;

  @override
  Widget build(BuildContext context) => Container(
        height: 58 * scale,
        padding: EdgeInsets.symmetric(horizontal: 42 * scale),
        color: const Color(0xFF101115),
        child: Row(children: [
          _Hint(
              label: 'B',
              text: strings.text('Back'),
              theme: theme,
              scale: scale),
          SizedBox(width: 30 * scale),
          _Hint(
              label: 'A',
              text: strings.text('Select'),
              theme: theme,
              scale: scale),
        ]),
      );
}

class _Hint extends StatelessWidget {
  const _Hint(
      {required this.label,
      required this.text,
      required this.theme,
      required this.scale});
  final String label;
  final String text;
  final LauncherTheme theme;
  final double scale;

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 27 * scale,
          height: 27 * scale,
          alignment: Alignment.center,
          decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: theme.muted, width: 1.5)),
          child: Text(label,
              style: TextStyle(color: theme.muted, fontSize: 14 * scale)),
        ),
        SizedBox(width: 9 * scale),
        Text(text, style: TextStyle(color: theme.muted, fontSize: 16 * scale)),
      ]);
}
