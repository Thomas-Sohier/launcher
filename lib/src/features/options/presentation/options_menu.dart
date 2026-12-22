// Layer 5 — the home tile Options menu (X on a tile).
//
// Same dialog language as the Power and Guide menus: a graphite panel over a
// dark scrim, a ruled list whose focused row wears the shared pulsing focus
// frame, and the button hints underneath. The Informations row swaps the list
// for a read-only view inside the same panel, so nothing appears or disappears.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';
import 'package:switch_launcher/src/shared/touch/touch_input.dart';
import 'package:switch_launcher/src/shared/widgets/controller_hints.dart';
import 'package:switch_launcher/src/shared/widgets/modal_panel.dart';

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
    if (view == null) return const SizedBox.shrink();
    return ModalScope(
      builder: (context) => _panel(context, view.node, view.details, view.rows),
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

    return ModalPanel(
      header: ModalHeader(
        icon: details ? Icons.info_outline_rounded : Icons.tune_rounded,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.text(details ? 'Informations' : 'Options'),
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
          line('Source', switch (node.source.kind) {
            CatalogSourceKind.local => strings.text('Local'),
            CatalogSourceKind.steam => strings.text('Steam'),
            CatalogSourceKind.flatpak => strings.text('Flatpak'),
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
          for (final row in rows)
            Touchable(
              target: TouchItem(TouchArea.choice, row),
              child: _OptionsItem(
                row: row,
                icon: _icons[row] ?? Icons.circle_outlined,
                label: strings.text(_labels[row] ?? ''),
              ),
            ),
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
    return ModalMenuItem(
      icon: icon,
      label: label,
      highlighted: highlighted,
      destructive: row == OptionsRow.close,
    );
  }
}
