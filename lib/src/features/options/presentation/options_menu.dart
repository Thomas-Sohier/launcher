// Layer 5 — the home tile Options menu (X on a tile).
//
// Same dialog language as the Power and Guide menus: a graphite panel over a
// dark scrim, a ruled list whose focused row wears the shared pulsing focus
// frame, and the button hints underneath. The Informations row swaps the list
// for a read-only view inside the same panel, so nothing appears or disappears.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class OptionsMenu extends ConsumerWidget {
  const OptionsMenu({super.key});

  /// Destructive entry: the only row whose glyph is coloured.
  static const dangerColour = Color(0xFFFF6B6B);

  static const _icons = <OptionsRow, IconData>{
    OptionsRow.details: Icons.info_outline_rounded,
    OptionsRow.remove: Icons.playlist_remove_rounded,
    OptionsRow.close: Icons.stop_circle_outlined,
  };

  static const _labels = <OptionsRow, String>{
    OptionsRow.details: 'Informations',
    OptionsRow.remove: 'Remove from the list',
    OptionsRow.close: 'Close software',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(optionsMenuProvider);
    if (state == null) return const SizedBox.shrink();
    final scope = context.launcher;
    final theme = scope.theme;
    final strings = scope.strings;
    final tokens = theme.overlay;
    final scale =
        tokens.scaleFor(MediaQuery.sizeOf(context).height) * scope.uiScale;
    final details = state.detailsVisible;

    Widget line(String label, String value) => Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.itemHorizontalPadding * scale,
        vertical: tokens.itemInset * scale * .35,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: tokens.panelWidth * scale * .3,
            child: Text(
              strings.text(label),
              style: theme.scaledTextStyle(
                theme.material.textTheme.bodyLarge,
                scale,
                theme.muted,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.scaledTextStyle(
                theme.material.textTheme.bodyLarge,
                scale,
                theme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );

    final node = state.node;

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
                          details
                              ? Icons.info_outline_rounded
                              : Icons.tune_rounded,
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
                                strings.text(
                                  details ? 'Informations' : 'Options',
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.scaledTextStyle(
                                  theme.material.textTheme.headlineSmall,
                                  scale,
                                  theme.onSurface,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              SizedBox(height: tokens.titleGap * scale),
                              Text(
                                node.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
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
                  ColoredBox(
                    color: theme.divider,
                    child: SizedBox(
                      height: scale.clamp(1.0, 2.0),
                      width: double.infinity,
                    ),
                  ),
                  SizedBox(height: tokens.itemInset * scale),
                  if (details) ...[
                    line('Source', switch (node.source.kind) {
                      CatalogSourceKind.local => strings.text('Local'),
                      CatalogSourceKind.steam => 'Steam',
                      CatalogSourceKind.flatpak => 'Flatpak',
                      CatalogSourceKind.desktop => strings.text('Applications'),
                      CatalogSourceKind.emulation => strings.text('Emulation'),
                      CatalogSourceKind.other => strings.text('Other'),
                    }),
                    line(
                      'Type',
                      node.launchSpec.type == EntryType.x11
                          ? strings.text('X11 window')
                          : strings.text('Native'),
                    ),
                    line('Profile', switch (node.launchSpec.profile) {
                      AppProfile.pausable => strings.text('Pausable'),
                      AppProfile.realtime => strings.text('Realtime session'),
                      AppProfile.background => strings.text('Background'),
                    }),
                    line(
                      'Command',
                      [
                        node.launchSpec.executable,
                        ...node.launchSpec.arguments,
                      ].join(' '),
                    ),
                    line('Identifier', node.id),
                  ] else
                    for (final row in state.rows)
                      Touchable(
                        target: TouchItem(TouchArea.choice, row),
                        child: _OptionsItem(
                          row: row,
                          icon: _icons[row] ?? Icons.circle_outlined,
                          label: strings.text(_labels[row] ?? ''),
                          scale: scale,
                        ),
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
                    unit: scale,
                  ),
                  if (!details) ...[
                    SizedBox(width: tokens.itemHorizontalPadding * scale),
                    ControllerHint(
                      button: 'A',
                      label: strings.text('OK'),
                      unit: scale,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OptionsItem extends ConsumerWidget {
  const _OptionsItem({
    required this.row,
    required this.icon,
    required this.label,
    required this.scale,
  });

  final OptionsRow row;
  final IconData icon;
  final String label;
  final double scale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      optionsMenuProvider.select((state) => state?.selected == row),
    );
    final theme = context.launcher.theme;
    final tokens = theme.overlay;
    final destructive = row == OptionsRow.close;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.itemInset * scale,
        vertical: tokens.itemInset * scale * .3,
      ),
      child: FocusFrame(
        active: highlighted,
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
                icon,
                color: destructive ? OptionsMenu.dangerColour : theme.onSurface,
                size: tokens.itemIconSize * scale,
              ),
              SizedBox(width: tokens.itemHorizontalPadding * scale * .7),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: theme.scaledTextStyle(
                    theme.material.textTheme.titleLarge,
                    scale,
                    theme.onSurface,
                    weight: FontWeight.w700,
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
