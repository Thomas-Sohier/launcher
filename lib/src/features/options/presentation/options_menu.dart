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
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';
import 'package:switch_launcher/src/shared/widgets/rule.dart';

class OptionsMenu extends ConsumerWidget {
  const OptionsMenu({super.key});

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
    return LauncherStyleScope.modal(
      child: Builder(builder: (context) => _panel(context, state)),
    );
  }

  Widget _panel(BuildContext context, OptionsMenuState state) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;
    final details = state.detailsVisible;

    Widget line(String label, String value) => Padding(
      padding: modal.detailLinePadding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: modal.detailLabelWidth,
            child: Text(strings.text(label), style: style.text.bodyMuted),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: style.text.body,
            ),
          ),
        ],
      ),
    );

    final node = state.node;

    return ColoredBox(
      color: style.colors.scrim,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: modal.panelWidth,
              decoration: style.surfaces.panel,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: modal.headerPadding,
                    child: Row(
                      children: [
                        Icon(
                          details
                              ? Icons.info_outline_rounded
                              : Icons.tune_rounded,
                          color: style.colors.accent,
                          size: modal.headerIconSize,
                        ),
                        SizedBox(width: modal.headerIconGap),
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
                                style: style.text.dialogTitle,
                              ),
                              SizedBox(height: modal.titleGap),
                              Text(
                                node.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: style.text.bodyMuted,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Rule(),
                  SizedBox(height: modal.itemInset),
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
                        ),
                      ),
                  SizedBox(height: modal.itemInset),
                ],
              ),
            ),
            SizedBox(height: modal.hintsGap),
            SizedBox(
              width: modal.panelWidth,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  ControllerHint(button: 'B', label: strings.text('Back')),
                  if (!details) ...[
                    SizedBox(width: modal.hintGap),
                    ControllerHint(button: 'A', label: strings.text('OK')),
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
  });

  final OptionsRow row;
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      optionsMenuProvider.select((state) => state?.selected == row),
    );
    final style = context.style;
    final modal = style.modal;
    final destructive = row == OptionsRow.close;

    return Padding(
      padding: modal.itemMargin,
      child: FocusFrame(
        active: highlighted,
        radius: style.radii.small,
        child: AnimatedContainer(
          duration: modal.animation,
          curve: Curves.easeOutCubic,
          height: modal.itemHeight,
          padding: modal.itemPadding,
          decoration: style.surfaces.menuRow(focused: highlighted),
          child: Row(
            children: [
              Icon(
                icon,
                color: destructive
                    ? style.colors.danger
                    : style.colors.onSurface,
                size: modal.itemIconSize,
              ),
              SizedBox(width: modal.itemIconGap),
              Expanded(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.menuItem,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
