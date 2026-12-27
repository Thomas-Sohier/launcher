// Content of a folder tile: up to three covers of its children and, in the
// fourth quarter, their count. A glyph when no child has a cover.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';

class FolderTilePreview extends StatelessWidget {
  const FolderTilePreview({
    super.key,
    required this.folder,
    required this.width,
    required this.height,
  });

  final CatalogFolder folder;
  final double width;
  final double height;

  /// Width of a cover in a tile of [width] x [height].
  static double coverWidth(HomeStyle home, double width, double height) {
    final gap = home.folderGap(height);
    return ((width - gap - 2 * home.folderGridPadding(gap)) / 2).clamp(
      1.0,
      double.infinity,
    );
  }

  /// The children, those already on screen beside the tile last.
  static Iterable<CatalogNode> _previewed(CatalogFolder folder) {
    if (folder is! AllSoftwareFolder) return folder.children;
    final shown = folder.shown;
    return [
      ...folder.children.where((child) => !shown.contains(child.id)),
      ...folder.children.where((child) => shown.contains(child.id)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final home = style.home;
    final badge = folder.badge;
    // Max three artworks: the last cell is reserved for the application count.
    final artworks = _previewed(
      folder,
    ).map((child) => child.artwork).whereType<Uri>().take(3).toList();
    final gap = home.folderGap(height);
    final cellWidth = coverWidth(home, width, height);
    // Nothing to preview: the glyph carries the count underneath.
    if (artworks.isEmpty) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            folder is AllSoftwareFolder
                ? LucideIcons.layoutGrid
                : LucideIcons.folder,
            size: home.folderIconSize(height),
            color: colors.muted,
          ),
          if (badge != null) ...[
            SizedBox(height: home.folderGlyphGap(height)),
            TileBadge(text: badge, size: home.badgeSize),
          ],
        ],
      );
    }

    Widget image(Uri artwork) => AppArtwork(
      artwork: artwork,
      width: cellWidth,
      borderRadius: home.folderCellBorder(height),
      fallback: ColoredBox(
        color: colors.surface,
        child: Icon(LucideIcons.imageOff, color: colors.muted),
      ),
    );

    Widget surface([Widget? child]) =>
        DecoratedBox(decoration: home.folderCell(height), child: child);

    // The bottom-right cell holds the child count instead of a fourth artwork.
    Widget cell(int i) {
      if (i < artworks.length) return image(artworks[i]);
      if (i == 3 && badge != null) {
        return surface(
          Center(
            child: Padding(
              padding: EdgeInsets.all(gap),
              // Four digits still hold in the quarter.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(badge, style: home.folderCount(height)),
              ),
            ),
          ),
        );
      }
      return surface();
    }

    return Padding(
      padding: EdgeInsets.all(home.folderGridPadding(gap)),
      child: Column(
        children: [
          for (var row = 0; row < 2; row++) ...[
            if (row > 0) SizedBox(height: gap),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cell(row * 2)),
                  SizedBox(width: gap),
                  Expanded(child: cell(row * 2 + 1)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
