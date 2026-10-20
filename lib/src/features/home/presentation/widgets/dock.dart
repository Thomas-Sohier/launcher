// Layer 5 — bottom dock of round action buttons (§5.1).
//
// Flat graphite discs with light glyphs, like the console HOME menu. The
// focused disc wears the shared focus frame and its name appears beneath it
// in the accent colour.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

// --- Constantes statiques (aucun rebuild, 0 allocation mémoire) ---------------

const Map<DockAction, IconData> _dockIcons = {
  DockAction.controllers: Icons.sports_esports_rounded,
  DockAction.settings: Icons.settings_rounded,
  DockAction.power: Icons.power_settings_new_rounded,
};

const Map<DockAction, String> _dockLabels = {
  DockAction.controllers: 'Controllers',
  DockAction.settings: 'System Settings',
  DockAction.power: 'Power',
};

// --- Widget Dock -------------------------------------------------------------

class Dock extends StatelessWidget {
  const Dock({
    super.key,
    this.actions = kDefaultDock,
    required this.theme,
    required this.metrics,
    this.strings = const AppStrings('en'),
    this.focusable = true,
  });

  final List<DockAction> actions;
  final LauncherTheme theme;
  final ResponsiveMetrics metrics;
  final AppStrings strings;

  /// False while a retained session pins the cursor on its tile: the dock
  /// keeps its place but shows no focus.
  final bool focusable;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: metrics.dockHeight,
      child: Align(
        alignment: Alignment.topCenter,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < actions.length; i++)
              Padding(
                padding: EdgeInsets.symmetric(horizontal: metrics.dockGap / 2),
                child: _DockButton(
                  index: i,
                  icon: _dockIcons[actions[i]] ?? Icons.circle_outlined,
                  label: strings.text(_dockLabels[actions[i]] ?? ''),
                  metrics: metrics,
                  theme: theme,
                  focusable: focusable,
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
    required this.label,
    required this.metrics,
    required this.theme,
    required this.focusable,
  });

  final int index;
  final IconData icon;
  final String label;
  final ResponsiveMetrics metrics;
  final LauncherTheme theme;
  final bool focusable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Chaque bouton surveille s'il est LUI-MÊME ciblé au gamepad
    final isFocused = ref.watch(
      focusProvider.select(
        (s) => s.region == FocusRegion.dock && s.dockIndex == index,
      ),
    );
    final isHighlighted = focusable && isFocused;
    final size = metrics.dockButtonSize;
    final tokens = theme.dock;

    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: FocusFrame(
              active: isHighlighted,
              theme: theme,
              unit: metrics.scale,
              circle: true,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tokens.fill,
                ),
                child: Icon(
                  icon,
                  size: size * tokens.iconFraction,
                  color: tokens.icon,
                ),
              ),
            ),
          ),
          // The name hangs under the disc without widening the dock row.
          Positioned(
            top: size + tokens.labelGap * metrics.scale,
            left: -size * 1.5,
            right: -size * 1.5,
            child: AnimatedOpacity(
              opacity: isHighlighted ? 1 : 0,
              duration: tokens.animation,
              child: Text(
                label,
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: theme.accent,
                  fontSize: metrics.dockLabelFontSize,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
