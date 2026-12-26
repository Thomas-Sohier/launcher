// Layer 5 — the selected tile's title & quiet metadata band, shared by the
// row and the folder grid.
//
// Google AI Studio layout: full-width band anchored inside [safeInset],
// bottom-aligned [gap] above the tile row. Left: crisp white title + muted
// metadata (`source · detail`). Right: accent favorite star + label when the
// selected entry is pinned.

import 'dart:math' as math;

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class TileTitleBand extends StatelessWidget {
  const TileTitleBand({
    super.key,
    required this.node,
    required this.anchorX,
    required this.tileWidth,
    required this.safeInset,
    this.leftInset,
    this.rightInset,
    required this.height,
    required this.gap,
    required this.visible,
    this.isFavorite = false,
  });

  final CatalogNode node;

  /// Centre X of the selected tile, kept for API compatibility.
  final double anchorX;
  final double tileWidth;
  final double safeInset;
  final double? leftInset;
  final double? rightInset;
  final double height;

  /// Space between the title's last line and the tile.
  final double gap;
  final bool visible;

  /// Shows the right-aligned accent favorite indicator when true.
  final bool isFavorite;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final surfaces = style.surfaces;
    final strings = context.launcher.strings;
    return SizedBox(
      height: height,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: context.motion.fast,
        child: Padding(
          padding: EdgeInsets.only(
            left: leftInset ?? safeInset,
            right: rightInset ?? safeInset,
            bottom: math.max(0.0, gap),
          ),
          child: Align(
            alignment: Alignment.bottomLeft,
            child: ContentSwitcher(
              value: node.id,
              direction: 0,
              from: .2,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(child: SelectedTitle(node: node)),
                  if (isFavorite) ...[
                    SizedBox(width: surfaces.consoleSectionGap),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.star_rounded,
                          size: surfaces.consoleIconSize,
                          color: colors.accent,
                        ),
                        SizedBox(width: surfaces.consoleSmallGap),
                        Text(
                          strings.text('Favorite'),
                          style: style.text.consoleSegmentLabel.copyWith(
                            color: colors.accent,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SelectedTitle extends StatelessWidget {
  const SelectedTitle({super.key, required this.node});

  final CatalogNode node;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final home = style.home;
    final strings = context.launcher.strings;
    final node = this.node;
    final detail = node is CatalogFolder
        ? strings.applicationCount(node.children.length)
        : node.subtitle;
    final badge = node is CatalogFolder ? null : node.badge;
    final metaParts = [
      if (badge != null && badge.isNotEmpty) badge,
      if (detail != null && detail.isNotEmpty) detail,
    ];
    return Text.rich(
      TextSpan(
        text: node.title,
        children: [
          if (metaParts.isNotEmpty) ...[
            TextSpan(text: '   ', style: home.selectedSubtitle),
            for (final (i, part) in metaParts.indexed) ...[
              if (i > 0)
                TextSpan(
                  text: ' · ',
                  style: home.selectedSubtitle.copyWith(
                    color: colors.textSubtle,
                  ),
                ),
              TextSpan(
                text: part,
                style: home.selectedSubtitle.copyWith(color: colors.muted),
              ),
            ],
          ],
        ],
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.left,
      style: home.selectedTitle.copyWith(color: colors.onSurface),
    );
  }
}
