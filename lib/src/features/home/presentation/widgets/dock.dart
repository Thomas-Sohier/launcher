// Layer 5 — bottom dock of round action buttons (§5.1).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

// --- Constantes statiques (aucun rebuild, 0 allocation mémoire) ---------------

const Map<DockAction, IconData> _dockIcons = {
  DockAction.allApps: Icons.apps,
  DockAction.categories: Icons.category_outlined,
  DockAction.media: Icons.play_circle_outline,
  DockAction.gallery: Icons.photo_library_outlined,
  DockAction.controllers: Icons.sports_esports_outlined,
  DockAction.settings: Icons.settings_outlined,
  DockAction.power: Icons.power_settings_new,
};

const Map<DockAction, Color> _dockColors = {
  DockAction.allApps: Color(0xFF4F9DFF), // blue
  DockAction.categories: Color(0xFFB07CFF), // purple
  DockAction.media: Color(0xFF3ED598), // green
  DockAction.gallery: Color(0xFFFF8A5C), // orange
  DockAction.controllers: Color(0xFF35D0E0), // cyan
  DockAction.settings: Color(0xFF9FB0C4), // slate
  DockAction.power: Color(0xFFFF5C6C), // red
};

// --- Widget Dock -------------------------------------------------------------

class Dock extends ConsumerWidget {
  const Dock({
    super.key,
    this.actions = const [
      DockAction.allApps,
      DockAction.categories,
      DockAction.media,
      DockAction.gallery,
      DockAction.controllers,
      DockAction.settings,
      DockAction.power,
    ],
    required this.theme,
    required this.metrics,
  });

  final List<DockAction> actions;
  final LauncherTheme theme;
  final ResponsiveMetrics metrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Écoute les métriques (ne rebuild QUE si la résolution de l'écran change)
    final buttonSize = metrics.dockButtonSize;
    final horizontalPadding = buttonSize * theme.dock.horizontalSpacingFraction;

    return SizedBox(
      height: metrics.dockHeight,
      child: Center(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < actions.length; i++)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
                child: _DockButton(
                  index: i, // 👈 On passe simplement l'index au bouton
                  icon: _dockIcons[actions[i]] ?? Icons.circle_outlined,
                  color: _dockColors[actions[i]] ?? theme.accent,
                  size: buttonSize,
                  theme: theme,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// --- Widget Bouton isolé -----------------------------------------------------

class _DockButton extends ConsumerWidget {
  const _DockButton({
    required this.index,
    required this.icon,
    required this.color,
    required this.size,
    required this.theme,
  });

  final int index;
  final IconData icon;
  final Color color;
  final double size;
  final LauncherTheme theme;

  Duration get _duration => theme.dock.animation;
  static const _curve = Curves.easeOutCubic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // 🎯 Chaque bouton surveille s'il est LUI-MÊME ciblé au gamepad
    final isHighlighted = ref.watch(
      focusProvider.select(
        (s) => s.region == FocusRegion.dock && s.dockIndex == index,
      ),
    );

    return RepaintBoundary(
      child: AnimatedScale(
        scale: isHighlighted ? theme.dock.selectedScale : 1.0,
        duration: _duration,
        curve: _curve,
        child: AnimatedContainer(
          duration: _duration,
          curve: _curve,
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isHighlighted
                ? color
                : color.withValues(alpha: theme.dock.idleOpacity),
            border: Border.all(
              color: isHighlighted
                  ? color
                  : color.withValues(alpha: theme.dock.idleBorderOpacity),
              width: 1.5,
            ),
            boxShadow: isHighlighted
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.45),
                      blurRadius: 20,
                      spreadRadius: 2,
                    )
                  ]
                : const [],
          ),
          child: Icon(
            icon,
            size: size * theme.dock.iconFraction,
            color: isHighlighted ? theme.dock.accentForeground : color,
          ),
        ),
      ),
    );
  }
}
