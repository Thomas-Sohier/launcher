// Content of a folder tile: a 2x2 preview of its children (the last cell
// holds the count) or, for "All software" / empty folders, a glyph.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_folder_node.dart';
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

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final home = style.home;
    final badge = folder.badge;
    // Max three artworks: the last cell is reserved for the application count.
    final artworks = folder.children
        .map((child) => child.artwork)
        .whereType<Uri>()
        .take(3)
        .toList();
    final gap = home.folderGap(height);
    final cellWidth = ((width - gap - 2 * home.folderGridPadding(gap)) / 2)
        .clamp(1.0, double.infinity);
    // Nothing to preview, or the "All software" tile, whose first artworks
    // would repeat the row: the glyph carries the count underneath.
    if (artworks.isEmpty || folder is AllSoftwareFolder) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            folder is AllSoftwareFolder
                ? Icons.apps_rounded
                : Icons.folder_rounded,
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
        child: Icon(Icons.image_not_supported_outlined, color: colors.muted),
      ),
    );

    Widget surface([Widget? child]) =>
        DecoratedBox(decoration: home.folderCell(height), child: child);

    // The bottom-right cell holds the child count instead of a fourth artwork.
    Widget cell(int i) {
      if (i < artworks.length) return image(artworks[i]);
      if (i == 3 && badge != null) {
        return surface(
          Center(child: Text(badge, style: home.folderCount(height))),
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
