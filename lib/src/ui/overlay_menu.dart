// Layer 5 — in-game pause overlay (§5.5, §6.8).
//
// Shown over a dimmed background when a `pausable` app is paused via Guide.
// Options: Resume / Quit / Settings. Controller-navigable.

import 'package:flutter/material.dart';

import 'theme.dart';

enum OverlayChoice { resume, quit, settings }

class OverlayMenu extends StatelessWidget {
  const OverlayMenu({
    super.key,
    required this.theme,
    required this.appTitle,
    required this.selected,
  });

  final LauncherTheme theme;
  final String appTitle;
  final OverlayChoice selected;

  static const List<OverlayChoice> order = [
    OverlayChoice.resume,
    OverlayChoice.quit,
    OverlayChoice.settings,
  ];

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
  Widget build(BuildContext context) {
    return Container(
      color: theme.overlayScrim,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              appTitle,
              style: TextStyle(
                color: theme.onSurface,
                fontSize: 34,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 8),
            Text('Paused',
                style: TextStyle(color: theme.muted, fontSize: 20)),
            const SizedBox(height: 36),
            for (final c in order) _item(c),
          ],
        ),
      ),
    );
  }

  Widget _item(OverlayChoice c) {
    final highlight = c == selected;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        width: 320,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        decoration: BoxDecoration(
          color: highlight ? theme.accent : Colors.white.withValues(alpha: 0.04),
          borderRadius: BorderRadius.circular(16),
          boxShadow: highlight
              ? [BoxShadow(color: theme.accent.withValues(alpha: 0.4), blurRadius: 20)]
              : const [],
        ),
        child: Row(
          children: [
            Icon(_icons[c],
                color: highlight ? Colors.black : theme.onSurface, size: 26),
            const SizedBox(width: 16),
            Text(
              _labels[c]!,
              style: TextStyle(
                color: highlight ? Colors.black : theme.onSurface,
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
