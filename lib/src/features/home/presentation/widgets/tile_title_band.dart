// Layer 5 — the selected tile's title & quiet metadata band, shared by the
// row and the folder grid.
//
// Band from [leftInset] to [rightInset], its line ending [gap] above the tiles.
// Left: the title, then muted metadata (`source · category · play time`). Right:
// accent favorite star + label when the selected entry is pinned.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/artwork_search/models/game_metadata.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/catalog/presentation/application_meta.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class TileTitleBand extends StatelessWidget {
  const TileTitleBand({
    super.key,
    required this.node,
    required this.leftInset,
    required this.rightInset,
    required this.height,
    required this.gap,
    required this.visible,
    this.isFavorite = false,
    this.played,
    this.metadata,
  });

  final CatalogNode node;

  final double leftInset;
  final double rightInset;
  final double height;

  /// Space between the title's last line and the tile.
  final double gap;
  final bool visible;

  /// Shows the right-aligned accent favorite indicator when true.
  final bool isFavorite;

  /// Time played (`42 h`); null when there is none to tell.
  final String? played;

  /// Optional locally cached game metadata (genre, year, score, synopsis).
  final GameMetadata? metadata;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final home = style.home;
    final strings = context.launcher.strings;
    return SizedBox(
      height: height,
      child: OverflowBox(
        minHeight: height,
        maxHeight: double.infinity,
        alignment: Alignment.bottomLeft,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: context.motion.fast,
          child: Padding(
            padding: EdgeInsets.only(
              left: leftInset,
              right: rightInset,
              bottom: gap,
            ),
            child: Align(
              alignment: Alignment.bottomLeft,
              child: ContentSwitcher(
                value: node.id,
                direction: 0,
                from: context.motion.switchFromSubtle,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SelectedTitle(
                            node: node,
                            played: played,
                            metadata: metadata,
                          ),
                        ),
                        if (isFavorite) ...[
                          SizedBox(width: home.titleMetaGap),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                FilledIcons.favorite,
                                size: home.favoriteIconSize,
                                color: colors.accent,
                              ),
                              SizedBox(width: home.favoriteGap),
                              Text(
                                strings.text('Favorite'),
                                style: home.favoriteLabel,
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                    if (metadata?.summary case final summary?
                        when summary.isNotEmpty)
                      Text(
                        summary,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: home.selectedSynopsis,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SelectedTitle extends StatelessWidget {
  const SelectedTitle({
    super.key,
    required this.node,
    this.played,
    this.metadata,
  });

  final CatalogNode node;

  /// Time played (`42 h`); null when there is none to tell.
  final String? played;
  final GameMetadata? metadata;

  @override
  Widget build(BuildContext context) {
    final home = context.style.home;
    final strings = context.launcher.strings;
    final node = this.node;
    final spans = applicationMetaSpans(
      home,
      source: switch (node) {
        CatalogFolder() => strings.applicationCount(node.children.length),
        CatalogApplication() => applicationSource(
          node,
          strings,
          metadata: metadata,
        ),
        _ => node.subtitle ?? '',
      },
      played: played,
    );
    return Text.rich(
      TextSpan(
        text: node.title,
        children: [
          if (spans.isNotEmpty) ...[
            WidgetSpan(child: SizedBox(width: home.titleMetaGap)),
            ...spans,
          ],
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: home.selectedTitle,
    );
  }
}
