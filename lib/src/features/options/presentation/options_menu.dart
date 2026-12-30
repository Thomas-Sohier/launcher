// Layer 5 — the home tile Options menu (X on a tile).
//
// Same dialog language as the Power and Guide menus: a graphite panel over a
// dark scrim, the application's cover and name, the action rows and the button
// hints. "Technical details" swaps the rows for a read-only view inside the same
// panel.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/domain/launch_spec.dart';
import 'package:switch_launcher/src/features/artwork_search/application/game_metadata_store.dart';
import 'package:switch_launcher/src/features/catalog/application/play_time.dart';
import 'package:switch_launcher/src/features/catalog/presentation/application_meta.dart';
import 'package:switch_launcher/src/features/energy/presentation/power_draw_lines.dart';
import 'package:switch_launcher/src/features/options/application/options_menu_provider.dart';
import 'package:switch_launcher/src/features/options/models/options_menu_state.dart';
import 'package:switch_launcher/src/providers/config_providers.dart';
import 'package:switch_launcher/src/shared/collections/value_collections.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/application_cover.dart';

class OptionsMenu extends ConsumerWidget {
  const OptionsMenu({super.key});

  static const _icons = <OptionsRow, IconData>{
    OptionsRow.play: LucideIcons.play,
    OptionsRow.configure: LucideIcons.gauge,
    OptionsRow.favorite: LucideIcons.star,
    OptionsRow.details: LucideIcons.info,
    OptionsRow.remove: LucideIcons.listX,
    OptionsRow.close: LucideIcons.circleStop,
  };

  static const _labels = <OptionsRow, String>{
    OptionsRow.play: 'Play',
    OptionsRow.configure: 'Game profile (performance & graphics)',
    OptionsRow.favorite: 'Add to favourites',
    OptionsRow.details: 'Technical details',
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

    return ModalPanel(
      header: ModalHeader(
        gap: modal.headerCoverGap,
        leading: ApplicationCover(
          title: node.title,
          artwork: node.artwork,
          size: modal.headerCoverSize,
          borderRadius: style.radii.borderMd,
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              node.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: style.text.consoleDialogTitle,
            ),
            _Meta(node),
          ],
        ),
      ),
      body: [
        SizedBox(height: modal.dialogInset),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: modal.dialogInset),
          child: details
              ? _Details(node)
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final (index, row) in rows.indexed) ...[
                      if (index > 0) SizedBox(height: modal.dialogRowGap),
                      Touchable(
                        target: TouchItem(TouchArea.choice, row),
                        child: _OptionsItem(
                          row: row,
                          nodeId: node.id,
                          icon: _icons[row] ?? LucideIcons.circle,
                          label: _labels[row] ?? '',
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ],
      hints: [
        ControllerHint(
          button: 'B',
          label: strings.text(details ? 'Options' : 'Close'),
        ),
      ],
    );
  }
}

/// "Flatpak · Streaming PC · 42 h", under the name.
class _Meta extends ConsumerWidget {
  const _Meta(this.node);

  final CatalogApplication node;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final played = ref.watch(
      playTimeProvider.select(
        (totals) => strings.playSpan(totals.value?[node.id] ?? Duration.zero),
      ),
    );
    final metadata = ref.watch(
      gameMetadataProvider.select((m) => m.value?[node.id]),
    );
    return Text.rich(
      TextSpan(
        children: applicationMetaSpans(
          context.style.home,
          source: applicationSource(node, strings, metadata: metadata),
          played: played,
        ),
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    );
  }
}

/// The read-only view: game metadata (when fetched), where the application
/// comes from and how it is started.
class _Details extends ConsumerWidget {
  const _Details(this.node);

  final CatalogApplication node;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = context.launcher.strings;
    final style = context.style;
    final modal = style.modal;
    final spec = node.launchSpec;
    final metadata = ref.watch(
      gameMetadataProvider.select((m) => m.value?[node.id]),
    );
    final hasRichMeta =
        metadata != null &&
        (metadata.developers.isNotEmpty ||
            metadata.releaseYear != null ||
            metadata.genres.isNotEmpty ||
            metadata.metacriticScore != null ||
            (metadata.summary != null && metadata.summary!.isNotEmpty));
    return Container(
      padding: modal.detailBoxPadding,
      decoration: style.surfaces.detailBox,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (hasRichMeta) ...[
            if (metadata.developers.isNotEmpty)
              ModalDetailLine(
                strings.text('Developer'),
                metadata.developers.join(', '),
              ),
            if (metadata.releaseYear case final year?)
              ModalDetailLine(strings.text('Release'), '$year'),
            if (metadata.genres.isNotEmpty)
              ModalDetailLine(
                strings.text('Genres'),
                metadata.genres.take(3).join(' · '),
              ),
            if (metadata.metacriticScore case final score?)
              ModalDetailLine('Metacritic', '$score / 100'),
            if (metadata.summary case final summary? when summary.isNotEmpty)
              Padding(
                padding: modal.detailLinePadding,
                child: Text(
                  summary,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: style.text.consoleRowDescription,
                ),
              ),
            Padding(padding: modal.detailRuleMargin, child: const Rule()),
          ],
          ModalDetailLine(
            strings.text('Source'),
            strings.text(node.source.kind.label),
          ),
          ModalDetailLine(
            strings.text('Profile'),
            strings.text(switch (spec.profile) {
              AppProfile.pausable => 'Pausable',
              AppProfile.realtime => 'Realtime session',
              AppProfile.background => 'Background',
            }),
          ),
          ModalDetailLine(strings.text('Identifier'), node.id),
          PowerDrawLines(node.id),
          Padding(padding: modal.detailRuleMargin, child: const Rule()),
          Padding(
            padding: modal.detailLinePadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  strings.text('Launch command'),
                  style: style.text.consoleDetailLabel,
                ),
                SizedBox(height: style.surfaces.consoleSmallGap),
                Container(
                  padding: modal.codePadding,
                  decoration: style.surfaces.codeBlock,
                  child: Text(
                    [spec.executable, ...spec.arguments].join(' '),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: style.text.consoleCode,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OptionsItem extends ConsumerWidget {
  const _OptionsItem({
    required this.row,
    required this.nodeId,
    required this.icon,
    required this.label,
  });

  final OptionsRow row;
  final String nodeId;
  final IconData icon;

  /// An AppStrings key.
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final highlighted = ref.watch(
      optionsMenuProvider.select((state) => state?.selected == row),
    );
    final pinned =
        row == OptionsRow.favorite &&
        ref.watch(
          favoriteEntryIdsProvider.select((ids) => ids.contains(nodeId)),
        );
    return ConsoleActionRow(
      icon: icon,
      label: context.launcher.strings.text(
        pinned ? 'Remove from favourites' : label,
      ),
      focused: highlighted,
      destructive: row == OptionsRow.close,
    );
  }
}
