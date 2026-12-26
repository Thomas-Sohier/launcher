// Layer 5 — the home tile Options menu (X on a tile).
//
// Same dialog language as the Power and Guide menus: a graphite panel over a
// dark scrim, a ruled list whose focused row wears the shared pulsing focus
// frame, and the button hints underneath. The Informations row swaps the list
// for a read-only view inside the same panel, so nothing appears or disappears.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/energy/presentation/power_draw_lines.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/application_cover.dart';

class OptionsMenu extends ConsumerWidget {
  const OptionsMenu({super.key});

  static const _icons = <OptionsRow, IconData>{
    OptionsRow.configure: Icons.tune_rounded,
    OptionsRow.details: Icons.info_outline_rounded,
    OptionsRow.remove: Icons.playlist_remove_rounded,
    OptionsRow.close: Icons.stop_circle_outlined,
  };

  static const _labels = <OptionsRow, String>{
    OptionsRow.configure: 'Configure',
    OptionsRow.details: 'Information',
    OptionsRow.remove: 'Remove from the list',
    OptionsRow.close: 'Close software',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Never the selection. `rows` is a fresh list: compared by value.
    final view = ref.watch(
      optionsMenuProvider.select(
        (state) => state == null
            ? null
            : (
                node: state.node,
                details: state.detailsVisible,
                rows: ValueList(state.rows),
              ),
      ),
    );
    return ModalPresence(
      child: view == null
          ? null
          : ModalScope(
              builder: (context) =>
                  _panel(context, view.node, view.details, view.rows),
            ),
    );
  }

  Widget _panel(
    BuildContext context,
    CatalogApplication node,
    bool details,
    List<OptionsRow> rows,
  ) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;
    final surfaces = style.surfaces;

    return ModalPanel(
      header: ModalHeader(
        leading: ApplicationCover(
          title: node.title,
          artwork: node.artwork,
          size: modal.coverRowSize,
          borderRadius: style.radii.borderMd,
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.text(details ? 'Information' : 'Options'),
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
      body: [
        SizedBox(height: modal.itemInset),
        if (details) ...[
          ModalDetailLine(
            strings.text('Source'),
            strings.text(node.source.kind.label),
          ),
          ModalDetailLine(
            strings.text('Profile'),
            switch (node.launchSpec.profile) {
              AppProfile.pausable => strings.text('Pausable'),
              AppProfile.realtime => strings.text('Realtime session'),
              AppProfile.background => strings.text('Background'),
            },
          ),
          ModalDetailLine(
            strings.text('Command'),
            [
              node.launchSpec.executable,
              ...node.launchSpec.arguments,
            ].join(' '),
          ),
          ModalDetailLine(strings.text('Identifier'), node.id),
          PowerDrawLines(node.id),
        ] else
          Padding(
            padding: EdgeInsets.symmetric(horizontal: modal.itemInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, row) in rows.indexed) ...[
                  if (index > 0) SizedBox(height: surfaces.consoleRowGap),
                  Touchable(
                    target: TouchItem(TouchArea.choice, row),
                    child: _OptionsItem(
                      row: row,
                      icon: _icons[row] ?? Icons.circle_outlined,
                      label: strings.text(_labels[row] ?? ''),
                    ),
                  ),
                ],
              ],
            ),
          ),
        SizedBox(height: modal.itemInset),
      ],
      hints: [
        ControllerHint(button: 'B', label: strings.text('Back')),
        if (!details) ControllerHint(button: 'A', label: strings.text('OK')),
      ],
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
    return ConsoleActionRow(
      icon: icon,
      label: label,
      focused: highlighted,
      destructive: row == OptionsRow.close,
    );
  }
}
