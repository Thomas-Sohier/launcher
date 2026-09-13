// Layer 5 — in-game pause overlay (§5.5, §6.8).
//
// Shown over a dimmed background when a `pausable` app is paused via Guide.
// Options: Resume / Quit / Settings. Controller-navigable.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/overlay/application/overlay_provider.dart';
import 'package:switch_launcher/src/features/overlay/models/overlay_choice.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';

class OverlayMenu extends ConsumerWidget {
  const OverlayMenu({
    super.key,
    required this.appTitle,
  });

  final String appTitle;

  static const List<OverlayChoice> order = [
    OverlayChoice.resume,
    OverlayChoice.quit,
    OverlayChoice.settings,
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Ne lit que les couleurs nécessaires à la structure globale
    final scrimColor =
        ref.watch(launcherThemeProvider.select((t) => t.overlayScrim));
    final onSurface =
        ref.watch(launcherThemeProvider.select((t) => t.onSurface));
    final muted = ref.watch(launcherThemeProvider.select((t) => t.muted));

    return Container(
      color: scrimColor,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              appTitle,
              style: TextStyle(
                color: onSurface,
                fontSize: 34,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Paused',
              style: TextStyle(color: muted, fontSize: 20),
            ),
            const SizedBox(height: 36),
            for (final choice in order) _OverlayItem(choice: choice),
          ],
        ),
      ),
    );
  }
}

/// Bouton d'action individuel du menu pause.
/// Se reconstruit UNIQUEMENT s'il gagne ou perd la sélection gamepad.
class _OverlayItem extends ConsumerWidget {
  const _OverlayItem({required this.choice});

  final OverlayChoice choice;

  static const _duration = Duration(milliseconds: 140);
  static const _curve = Curves.easeOutCubic;

  static const Map<OverlayChoice, String> _labels = {
    OverlayChoice.resume: 'Resume',
    OverlayChoice.quit: 'Quit',
    OverlayChoice.settings: 'Settings',
  };

  static const Map<OverlayChoice, IconData> _icons = {
    OverlayChoice.resume: Icons.play_arrow,
    OverlayChoice.quit: Icons.stop,
    OverlayChoice.settings: Icons.settings,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 🎯 Sélecteur granulaire : ne compare qu'un booléen.
    final highlight = ref.watch(
      overlayProvider.select((currentChoice) => currentChoice == choice),
    );

    final accent = ref.watch(launcherThemeProvider.select((t) => t.accent));
    final onSurface =
        ref.watch(launcherThemeProvider.select((t) => t.onSurface));

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: RepaintBoundary(
        child: AnimatedContainer(
          duration: _duration,
          curve: _curve,
          width: 320,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: highlight ? accent : Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(16),
            boxShadow: highlight
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: 0.4),
                      blurRadius: 20,
                      spreadRadius: 1,
                    )
                  ]
                : const [],
          ),
          child: Row(
            children: [
              Icon(
                _icons[choice],
                color: highlight ? const Color(0xFF14161A) : onSurface,
                size: 26,
              ),
              const SizedBox(width: 16),
              Text(
                _labels[choice]!,
                style: TextStyle(
                  color: highlight ? const Color(0xFF14161A) : onSurface,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
