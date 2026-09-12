// Layer 5 — bottom dock of round action buttons (§5.1).
//
// Each action carries its own accent colour so the dock reads with a bit of
// life even unfocused (tinted icon + faint fill); the focused button fills
// fully with its colour and lifts with a soft glow.

import 'package:flutter/material.dart';

import 'focus_controller.dart';
import 'layout.dart';
import 'theme.dart';

class Dock extends StatelessWidget {
  const Dock({
    super.key,
    required this.actions,
    required this.selectedIndex,
    required this.focused,
    required this.metrics,
    required this.theme,
  });

  final List<DockAction> actions;
  final int selectedIndex;
  final bool focused;
  final ResponsiveMetrics metrics;
  final LauncherTheme theme;

  static const Map<DockAction, IconData> _icons = {
    DockAction.allApps: Icons.apps,
    DockAction.categories: Icons.category_outlined,
    DockAction.media: Icons.play_circle_outline,
    DockAction.gallery: Icons.photo_library_outlined,
    DockAction.controllers: Icons.sports_esports_outlined,
    DockAction.settings: Icons.settings_outlined,
    DockAction.power: Icons.power_settings_new,
  };

  // Per-action accent colours (§5.1 dock; keeps the row lively).
  static const Map<DockAction, Color> _colors = {
    DockAction.allApps: Color(0xFF4F9DFF), // blue
    DockAction.categories: Color(0xFFB07CFF), // purple
    DockAction.media: Color(0xFF3ED598), // green
    DockAction.gallery: Color(0xFFFF8A5C), // orange
    DockAction.controllers: Color(0xFF35D0E0), // cyan
    DockAction.settings: Color(0xFF9FB0C4), // slate
    DockAction.power: Color(0xFFFF5C6C), // red
  };

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    return SizedBox(
      height: m.dockHeight,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < actions.length; i++)
              Padding(
                padding:
                    EdgeInsets.symmetric(horizontal: m.dockButtonSize * 0.2),
                child: _DockButton(
                  icon: _icons[actions[i]] ?? Icons.circle_outlined,
                  color: _colors[actions[i]] ?? theme.accent,
                  size: m.dockButtonSize,
                  highlight: focused && i == selectedIndex,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DockButton extends StatelessWidget {
  const _DockButton({
    required this.icon,
    required this.color,
    required this.size,
    required this.highlight,
  });

  final IconData icon;
  final Color color;
  final double size;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    return AnimatedScale(
      scale: highlight ? 1.18 : 1.0,
      duration: const Duration(milliseconds: 160),
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          // Faint tinted fill when idle, full colour when focused.
          color: highlight ? color : color.withValues(alpha: 0.12),
          border: Border.all(
            color: highlight ? color : color.withValues(alpha: 0.55),
            width: 1.5,
          ),
          boxShadow: highlight
              ? [BoxShadow(color: color.withValues(alpha: 0.45), blurRadius: 20)]
              : const [],
        ),
        child: Icon(
          icon,
          size: size * 0.5,
          // Dark glyph on the bright focused fill; tinted glyph when idle.
          color: highlight ? const Color(0xFF14161A) : color,
        ),
      ),
    );
  }
}
