// Layer 5 — bottom dock of round action buttons (§5.1).
//
// Flat graphite discs with light glyphs, like the console HOME menu. The
// focused disc wears the shared focus frame and its name appears beneath it
// in the accent colour.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/home/application/focus_provider.dart';
import 'package:switch_launcher/src/features/home/models/focus_state.dart';
import 'package:switch_launcher/src/providers/update_providers.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

// --- Constantes statiques (aucun rebuild, 0 allocation mémoire) ---------------

const Map<DockAction, IconData> _dockIcons = {
  DockAction.library: LucideIcons.layoutGrid,
  DockAction.controllers: LucideIcons.gamepad2,
  DockAction.settings: LucideIcons.settings,
  DockAction.quickMenu: LucideIcons.slidersHorizontal,
  DockAction.desktop: LucideIcons.monitor,
  DockAction.power: LucideIcons.power,
};

const Map<DockAction, String> _dockLabels = {
  DockAction.library: 'Library',
  DockAction.controllers: 'Controllers',
  DockAction.settings: 'System Settings',
  DockAction.quickMenu: 'Quick menu',
  DockAction.desktop: 'Desktop',
  DockAction.power: 'Power',
};

// --- Widget Dock -------------------------------------------------------------

class Dock extends StatelessWidget {
  const Dock({super.key, this.actions = kDefaultDock, required this.metrics});

  final List<DockAction> actions;
  final ResponsiveMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final strings = context.launcher.strings;
    return SizedBox(
      height: metrics.dockHeight,
      child: Align(
        alignment: Alignment.topCenter,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < actions.length; i++)
              Padding(
                padding: context.style.home.dockButtonPadding(metrics.dockGap),
                child: _DockButton(
                  index: i,
                  action: actions[i],
                  icon: _dockIcons[actions[i]] ?? LucideIcons.circle,
                  label: strings.text(_dockLabels[actions[i]] ?? ''),
                  metrics: metrics,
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
    required this.action,
    required this.icon,
    required this.label,
    required this.metrics,
  });

  final int index;
  final DockAction action;
  final IconData icon;
  final String label;
  final ResponsiveMetrics metrics;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Chaque bouton surveille s'il est LUI-MÊME ciblé au gamepad
    final isHighlighted = ref.watch(
      focusProvider.select(
        (s) => s.region == FocusRegion.dock && s.dockIndex == index,
      ),
    );
    final hasBadge =
        action == DockAction.settings && ref.watch(hasUpdateAvailableProvider);
    final style = context.style;
    final home = style.home;
    final size = metrics.dockButtonSize;

    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Touchable(
              target: TouchItem(TouchArea.dock, index),
              child: FocusFrame(
                active: isHighlighted,
                circle: true,
                child: DecoratedBox(
                  decoration: home.dockDisc,
                  child: Icon(
                    icon,
                    size: size * home.dockIconFraction,
                    color: isHighlighted
                        ? style.colors.onSurface
                        : style.colors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          if (hasBadge)
            Positioned(
              top: home.dockBadgeInset,
              right: home.dockBadgeInset,
              child: DecoratedBox(
                decoration: home.dockBadge,
                child: SizedBox.square(dimension: home.dockBadgeSize),
              ),
            ),
          // The name hangs under the disc without widening the dock row.
          Positioned(
            top: size + home.dockLabelGap,
            left: -home.dockLabelOverhang(size),
            right: -home.dockLabelOverhang(size),
            child: AnimatedOpacity(
              opacity: isHighlighted ? 1 : 0,
              duration: context.motion.fast,
              child: Text(
                label,
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: home.dockLabel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
