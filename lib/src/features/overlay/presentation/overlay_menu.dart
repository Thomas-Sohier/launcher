// Layer 5 — responsive, localised in-game pause overlay.
//
// A console-style dialog: graphite panel over a dark scrim, the application
// name and its state in a header, then a ruled list whose focused row wears
// the shared pulsing focus frame. Button hints sit under the panel.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class OverlayMenu extends ConsumerWidget {
  const OverlayMenu({
    super.key,
    required this.appTitle,
    this.sessionKind = OverlaySessionKind.localPaused,
  });

  final String appTitle;
  final OverlaySessionKind sessionKind;

  static const order = <OverlayChoice>[
    OverlayChoice.resume,
    OverlayChoice.home,
    OverlayChoice.quit,
    OverlayChoice.settings,
    OverlayChoice.power,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(launcherThemeProvider);
    final strings = ref.watch(stringsProvider);
    final tokens = theme.overlay;
    final scale = tokens.scaleFor(MediaQuery.sizeOf(context).height);
    final streaming = sessionKind == OverlaySessionKind.moonlightActive;
    final divider = ColoredBox(
      color: theme.divider,
      child: SizedBox(height: scale.clamp(1.0, 2.0), width: double.infinity),
    );

    return ColoredBox(
      color: theme.overlayScrim,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: tokens.panelWidth * scale,
              decoration: BoxDecoration(
                color: tokens.panel,
                borderRadius: BorderRadius.circular(tokens.panelRadius * scale),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: .45),
                    blurRadius: 40 * scale,
                    offset: Offset(0, 12 * scale),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: tokens.headerHorizontalPadding * scale,
                      vertical: tokens.headerVerticalPadding * scale,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          streaming
                              ? Icons.cast_connected_rounded
                              : Icons.pause_circle_filled_rounded,
                          color: theme.accent,
                          size: tokens.itemIconSize * scale * 1.6,
                        ),
                        SizedBox(
                          width: tokens.itemHorizontalPadding * scale * .6,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                appTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.scaledTextStyle(
                                  theme.material.textTheme.headlineSmall,
                                  scale,
                                  theme.onSurface,
                                  weight: FontWeight.w500,
                                ),
                              ),
                              SizedBox(height: tokens.titleGap * scale),
                              Text(
                                strings.text(
                                  streaming ? 'Active stream' : 'Paused',
                                ),
                                style: theme.scaledTextStyle(
                                  theme.material.textTheme.bodyLarge,
                                  scale,
                                  theme.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  divider,
                  SizedBox(height: tokens.itemInset * scale),
                  for (final choice in order)
                    _OverlayItem(
                      choice: choice,
                      theme: theme,
                      strings: strings,
                      scale: scale,
                      sessionKind: sessionKind,
                    ),
                  SizedBox(height: tokens.itemInset * scale),
                ],
              ),
            ),
            SizedBox(height: tokens.headerVerticalPadding * scale),
            SizedBox(
              width: tokens.panelWidth * scale,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ControllerHint(
                    button: 'B',
                    label: strings.text('Back'),
                    theme: theme,
                    unit: scale,
                  ),
                  SizedBox(width: tokens.itemHorizontalPadding * scale),
                  ControllerHint(
                    button: 'A',
                    label: strings.text('OK'),
                    theme: theme,
                    unit: scale,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverlayItem extends ConsumerWidget {
  const _OverlayItem({
    required this.choice,
    required this.theme,
    required this.strings,
    required this.scale,
    required this.sessionKind,
  });

  final OverlayChoice choice;
  final LauncherTheme theme;
  final AppStrings strings;
  final double scale;
  final OverlaySessionKind sessionKind;

  String _label() => switch (choice) {
    OverlayChoice.resume =>
      sessionKind == OverlaySessionKind.moonlightActive
          ? strings.text('Return to stream')
          : strings.text('Resume'),
    OverlayChoice.home => strings.text('Return to home'),
    OverlayChoice.quit =>
      sessionKind == OverlaySessionKind.moonlightActive
          ? strings.text('Disconnect')
          : strings.text('Quit'),
    OverlayChoice.settings => strings.text('Settings'),
    OverlayChoice.power => strings.text('Power'),
  };
  static const _icons = <OverlayChoice, IconData>{
    OverlayChoice.resume: Icons.play_arrow_rounded,
    OverlayChoice.home: Icons.home_rounded,
    OverlayChoice.quit: Icons.close_rounded,
    OverlayChoice.settings: Icons.settings_rounded,
    OverlayChoice.power: Icons.power_settings_new_rounded,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      overlayProvider.select((current) => current == choice),
    );
    final tokens = theme.overlay;
    final quit = choice == OverlayChoice.quit;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.itemInset * scale,
        vertical: tokens.itemInset * scale * .3,
      ),
      child: FocusFrame(
        active: highlighted,
        theme: theme,
        unit: scale,
        radius: 4 * scale,
        child: AnimatedContainer(
          duration: tokens.animation,
          curve: Curves.easeOutCubic,
          height: tokens.itemHeight * scale,
          padding: EdgeInsets.symmetric(
            horizontal: tokens.itemHorizontalPadding * scale,
          ),
          decoration: BoxDecoration(
            color: highlighted ? tokens.focusedFill : Colors.transparent,
            borderRadius: BorderRadius.circular(4 * scale),
          ),
          child: Row(
            children: [
              Icon(
                _icons[choice],
                color: quit ? const Color(0xFFFF6B6B) : theme.onSurface,
                size: tokens.itemIconSize * scale,
              ),
              SizedBox(width: tokens.itemHorizontalPadding * scale * .7),
              Expanded(
                child: Text(
                  _label(),
                  overflow: TextOverflow.ellipsis,
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.titleLarge,
                    scale,
                    theme.onSurface,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
