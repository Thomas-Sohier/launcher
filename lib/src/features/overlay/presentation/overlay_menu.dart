// Layer 5 — responsive, localised in-game pause overlay.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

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
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = ref.watch(launcherThemeProvider);
    final strings = ref.watch(stringsProvider);
    final tokens = theme.overlay;
    final scale = tokens.scaleFor(MediaQuery.sizeOf(context).height);

    return ColoredBox(
      color: theme.overlayScrim,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              appTitle,
              style: theme.scaledTextStyle(
                theme.material.textTheme.displaySmall,
                scale,
                theme.onSurface,
                weight: FontWeight.w700,
              ),
            ),
            SizedBox(height: tokens.titleGap * scale),
            Text(
              strings.text(
                sessionKind == OverlaySessionKind.moonlightActive
                    ? 'Active stream'
                    : 'Paused',
              ),
              style: theme.scaledTextStyle(
                theme.material.textTheme.bodyLarge,
                scale,
                theme.muted,
              ),
            ),
            SizedBox(height: tokens.menuGap * scale),
            for (final choice in order)
              _OverlayItem(
                choice: choice,
                theme: theme,
                strings: strings,
                scale: scale,
                sessionKind: sessionKind,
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
  };
  static const _icons = <OverlayChoice, IconData>{
    OverlayChoice.resume: Icons.play_arrow,
    OverlayChoice.home: Icons.home,
    OverlayChoice.quit: Icons.stop,
    OverlayChoice.settings: Icons.settings,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      overlayProvider.select((current) => current == choice),
    );
    final tokens = theme.overlay;

    return Padding(
      padding: EdgeInsets.symmetric(vertical: tokens.itemSpacing * scale),
      child: RepaintBoundary(
        child: AnimatedContainer(
          duration: tokens.animation,
          curve: Curves.easeOutCubic,
          width: tokens.itemWidth * scale,
          padding: EdgeInsets.symmetric(
            horizontal: tokens.itemHorizontalPadding * scale,
            vertical: tokens.itemVerticalPadding * scale,
          ),
          decoration: BoxDecoration(
            color: highlighted ? theme.accent : tokens.idleFill,
            borderRadius: BorderRadius.circular(tokens.itemRadius * scale),
            boxShadow: highlighted
                ? [
                    BoxShadow(
                      color: theme.accent.withValues(alpha: .4),
                      blurRadius: 20 * scale,
                      spreadRadius: scale,
                    ),
                  ]
                : const [],
          ),
          child: Row(
            children: [
              Icon(
                _icons[choice],
                color: highlighted ? tokens.accentForeground : theme.onSurface,
                size: tokens.itemIconSize * scale,
              ),
              SizedBox(width: tokens.itemHorizontalPadding * scale * .8),
              Expanded(
                child: Text(
                  _label(),
                  overflow: TextOverflow.ellipsis,
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.titleLarge,
                    scale,
                    highlighted ? tokens.accentForeground : theme.onSurface,
                    weight: FontWeight.w600,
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
