// Tile rendering shared by the home row and the open-folder grid (layer 5).
//
// A tile shows artwork (or a generated placeholder), the optional badge pill,
// the favourites star and, for the session kept at the launcher, a pause
// indicator; a folder tile draws a 2×2 preview of its children plus
// the child count. Nothing here knows where an application comes from: the
// folder case is driven by the `CatalogFolder` type alone.

import 'dart:io';

import 'package:flutter/material.dart';

import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';

class SelectedTitle extends StatelessWidget {
  const SelectedTitle({super.key, required this.node});

  final CatalogNode node;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final home = context.style.home;
    final node = this.node;
    final detail = node is CatalogFolder
        ? scope.strings.applicationCount(node.children.length)
        : node.subtitle;
    return Align(
      alignment: const Alignment(0, .1),
      child: Text.rich(
        TextSpan(
          text: node.title,
          children: [
            if (detail != null && detail.isNotEmpty)
              TextSpan(text: '  $detail', style: home.selectedSubtitle),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: home.selectedTitle,
      ),
    );
  }
}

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
    final scope = context.launcher;
    final style = context.style;
    final colors = style.colors;
    final home = style.home;
    final badgeFontSize = home.badgeSize;
    final iconPath = _resolvePath(scope.assetsRoot);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final entry = this.entry;

    return ClipRRect(
      borderRadius: home.tileBorder(radius),
      child: ColoredBox(
        color: colors.tilePlaceholder,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (entry is CatalogFolder)
              _folderPreview(context, entry, dpr, scope.assetsRoot)
            else if (iconPath != null)
              Image.file(
                File(iconPath),
                fit: BoxFit.cover,
                // Optimisation VRAM : décodage à la taille réelle affichée
                cacheWidth: (width * dpr).round(),
                // Zéro appel à existsSync() : si le fichier n'existe pas,
                // le framework bascule de façon asynchrone sur errorBuilder.
                errorBuilder: (_, __, ___) => _placeholder(context),
              )
            else
              _placeholder(context),
            // Folder tiles count their children inside the preview grid: a
            // pill laid over the artwork would hide the fourth thumbnail and
            // its caption.
            if (entry.badge != null && entry is! CatalogFolder)
              Positioned(
                right: height * .045,
                bottom: height * .045,
                child: TileBadge(text: entry.badge!, size: badgeFontSize),
              ),
            // Y pins a tile into the favourites row; the star is the only
            // trace on the tile itself (the row is duplicated above the
            // sections, like the console's favourites).
            if (favorite && entry is! CatalogFolder)
              Positioned(
                right: height * .045,
                top: height * .045,
                child: FavoriteStar(size: height * .11),
              ),
            if (session && entry is CatalogApplication)
              Positioned(
                left: height * .045,
                top: height * .045,
                child: SessionIndicator(size: badgeFontSize),
              ),
          ],
        ),
      ),
    );
  }

  Widget _folderPreview(
    BuildContext context,
    CatalogFolder folder,
    double dpr,
    String assetsRoot,
  ) {
    final style = context.style;
    final colors = style.colors;
    final home = style.home;
    final badgeFontSize = home.badgeSize;
    final badge = folder.badge;
    // Max three artworks: the last cell is reserved for the application count.
    final artworks = folder.children
        .map((child) => child.artwork)
        .whereType<Uri>()
        .take(3)
        .toList();
    final gap = height * .035;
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
            size: height * .36,
            color: colors.muted,
          ),
          if (badge != null) ...[
            SizedBox(height: height * .05),
            TileBadge(text: badge, size: badgeFontSize),
          ],
        ],
      );
    }
    Widget image(Uri artwork) {
      final path = artwork.scheme == 'file'
          ? artwork.toFilePath()
          : resolveAssetPath(assetsRoot, artwork.toString());
      return ClipRRect(
        borderRadius: home.folderCellBorder(height),
        child: Image.file(
          File(path),
          fit: BoxFit.cover,
          // Same decode size as the tile itself: one cache entry per artwork.
          cacheWidth: (width * dpr).round(),
          errorBuilder: (_, __, ___) => ColoredBox(
            color: colors.surface,
            child: Icon(
              Icons.image_not_supported_outlined,
              color: colors.muted,
            ),
          ),
        ),
      );
    }

    Widget surface([Widget? child]) =>
        DecoratedBox(decoration: home.folderCell(height), child: child);

    // Folders read as a 2×2 grid of their content, like a console group. The
    // bottom-right cell holds the child count instead of a fourth artwork.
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
      padding: EdgeInsets.all(gap * 1.6),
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

  String? _resolvePath(String assetsRoot) {
    final artwork = entry.artwork;
    if (artwork == null) return null;
    if (artwork.scheme == 'file') return artwork.toFilePath();
    final raw = artwork.toString();
    return resolveAssetPath(assetsRoot, raw);
  }

  Widget _placeholder(BuildContext context) {
    final hash = entry.title.codeUnits.fold<int>(0, (a, c) => a + c);
    final hue = ((hash * 37) % 360).toDouble();
    final top = HSVColor.fromAHSV(1, hue, .55, .62).toColor();
    final bottom = HSVColor.fromAHSV(1, (hue + 24) % 360, .7, .36).toColor();
    final initial = entry.title.isEmpty
        ? '?'
        : entry.title.characters.first.toUpperCase();

    final home = context.style.home;
    final badgeFontSize = home.badgeSize;

    return DecoratedBox(
      decoration: home.placeholderCover(top, bottom),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(child: Text(initial, style: home.tileMonogram(height))),
          Positioned(
            left: height * .06,
            right: height * .06,
            // A badge pill sits in the bottom-right corner: the caption rises
            // above it rather than running underneath (TileBadge is 1.5× its
            // font size tall).
            bottom: entry.badge == null
                ? height * .07
                : height * .045 + badgeFontSize * 1.5 + height * .03,
            child: Text(
              entry.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: home.tileCaption(height),
            ),
          ),
        ],
      ),
    );
  }
}

class TileBadge extends StatelessWidget {
  const TileBadge({super.key, required this.text, required this.size});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final home = context.style.home;
    return DecoratedBox(
      decoration: home.badge(size),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: size * .5,
          vertical: size * .25,
        ),
        child: Text(
          text,
          style: home.pillText(size, letterSpacing: size * .04),
        ),
      ),
    );
  }
}

/// Pill on the retained session's tile: the local application is paused.
class SessionIndicator extends StatelessWidget {
  const SessionIndicator({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return DecoratedBox(
      key: const ValueKey('retained-session-indicator'),
      decoration: style.home.sessionIndicator(size),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: size * .6,
          vertical: size * .35,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.pause_rounded,
              color: style.colors.accent,
              size: size * 1.3,
            ),
            SizedBox(width: size * .35),
            Text(
              context.launcher.strings.text('Paused'),
              style: style.home.pillText(size),
            ),
          ],
        ),
      ),
    );
  }
}

class FavoriteStar extends StatelessWidget {
  const FavoriteStar({super.key, required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    return DecoratedBox(
      decoration: style.home.favoriteStar,
      child: Padding(
        padding: EdgeInsets.all(size * .22),
        child: Icon(Icons.star_rounded, color: style.colors.accent, size: size),
      ),
    );
  }
}
