// Tile rendering shared by the home row and the open-folder grid (layer 5).
//
// ClipRRect -> surface -> media (folder preview, artwork or placeholder
// cover) -> positioned overlays. Nothing here knows where an application
// comes from: the folder case is driven by the `CatalogFolder` type alone.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_nodes.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/folder_tile_preview.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';

export 'package:switch_launcher/src/features/home/presentation/widgets/tile_title_band.dart'
    show SelectedTitle;

class CatalogTile extends StatelessWidget {
  const CatalogTile({
    super.key,
    required this.entry,
    required this.width,
    required this.height,
    required this.radius,
    required this.favorite,
    this.session = false,
  });

  final CatalogNode entry;
  final double width;
  final double height;
  final double radius;
  final bool favorite;

  /// The application kept alive at the launcher (Guide › Home): its tile
  /// leads the row and says it is paused.
  final bool session;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final colors = style.colors;
    final home = style.home;
    final inset = home.tileInset(height);
    final entry = this.entry;
    final isFolder = entry is CatalogFolder;

    return ClipRRect(
      borderRadius: home.tileBorder(radius),
      child: ColoredBox(
        color: colors.tilePlaceholder,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (entry is CatalogFolder)
              FolderTilePreview(folder: entry, width: width, height: height)
            else
              AppArtwork(
                artwork: entry.artwork,
                width: width,
                // On the picture only: a generated cover is dark already, and
                // its caption stays legible.
                overlay: DecoratedBox(decoration: home.coverScrim),
                fallback: AppPlaceholderCover(
                  title: entry.title,
                  height: height,
                ),
              ),
            // Retained session indicator at top-left when the app is paused.
            if (!isFolder && session && entry is CatalogApplication)
              Positioned(
                left: inset,
                top: inset,
                child: SessionIndicator(
                  label: context.launcher.strings.text('Paused'),
                  size: home.badgeSize,
                ),
              ),
            // Favourite star at top-right when pinned.
            if (!isFolder && favorite)
              Positioned(
                right: inset,
                top: inset,
                child: FavoriteStar(size: home.favoriteStarSize(height)),
              ),
            // Subtle crisp hairline frame separating cover art from the canvas.
            IgnorePointer(
              child: DecoratedBox(decoration: home.tileOutline(radius)),
            ),
          ],
        ),
      ),
    );
  }
}
