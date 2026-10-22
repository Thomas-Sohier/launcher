// Tile rendering shared by the home row and the open-folder grid (layer 5).
//
// A tile shows artwork (or a generated placeholder), the optional badge pill,
// the favourites star and, for the session kept at the launcher, a pause or
// stream indicator; a folder tile draws a 2×2 preview of its children plus
// the child count. Nothing here knows where an application comes from: the
// folder case is driven by the `CatalogFolder` type alone.

import 'dart:io';

import 'package:flutter/material.dart';

import 'package:switch_launcher/src/features/catalog/application/catalog_order.dart';
import 'package:switch_launcher/src/features/catalog/models/catalog_application.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

class SelectedTitle extends StatelessWidget {
  const SelectedTitle({super.key, required this.node, required this.metrics});

  final CatalogNode node;
  final ResponsiveMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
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
              TextSpan(
                text: '  $detail',
                style: TextStyle(
                  color: theme.muted,
                  fontSize: metrics.subtitleFontSize,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: theme.accent,
          fontSize: metrics.titleFontSize,
          fontWeight: FontWeight.w700,
          height: 1.1,
        ),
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
    required this.badgeFontSize,
    required this.favorite,
    this.session = false,
  });

  final CatalogNode entry;
  final double width;
  final double height;
  final double radius;
  final double badgeFontSize;
  final bool favorite;

  /// The application kept alive at the launcher (Guide › Home): its tile
  /// leads the row and says whether it is paused or still streaming.
  final bool session;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    final iconPath = _resolvePath(scope.assetsRoot);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final entry = this.entry;

    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: theme.tilePlaceholder,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (entry is CatalogFolder)
              _folderPreview(entry, dpr, theme, scope.assetsRoot)
            else if (iconPath != null)
              Image.file(
                File(iconPath),
                fit: BoxFit.cover,
                // Optimisation VRAM : décodage à la taille réelle affichée
                cacheWidth: (width * dpr).round(),
                // Zéro appel à existsSync() : si le fichier n'existe pas,
                // le framework bascule de façon asynchrone sur errorBuilder.
                errorBuilder: (_, __, ___) => _placeholder(),
              )
            else
              _placeholder(),
            // Folder tiles count their children inside the preview grid: a
            // pill laid over the artwork would hide the fourth thumbnail and
            // its caption.
            if (entry.badge != null && entry is! CatalogFolder)
              Positioned(
                right: height * .045,
                bottom: height * .045,
                child: TileBadge(text: entry.badge!, fontSize: badgeFontSize),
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
                child: SessionIndicator(
                  remote: entry.launchSpec.profile == AppProfile.realtime,
                  fontSize: badgeFontSize,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _folderPreview(
    CatalogFolder folder,
    double dpr,
    LauncherTheme theme,
    String assetsRoot,
  ) {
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
            color: theme.muted,
          ),
          if (badge != null) ...[
            SizedBox(height: height * .05),
            TileBadge(text: badge, fontSize: badgeFontSize),
          ],
        ],
      );
    }
    Widget image(Uri artwork) {
      final path = artwork.scheme == 'file'
          ? artwork.toFilePath()
          : resolveAssetPath(assetsRoot, artwork.toString());
      return ClipRRect(
        borderRadius: BorderRadius.circular(height * .02),
        child: Image.file(
          File(path),
          fit: BoxFit.cover,
          // Same decode size as the tile itself: one cache entry per artwork.
          cacheWidth: (width * dpr).round(),
          errorBuilder: (_, __, ___) => ColoredBox(
            color: theme.surface,
            child: Icon(Icons.image_not_supported_outlined, color: theme.muted),
          ),
        ),
      );
    }

    Widget surface([Widget? child]) => DecoratedBox(
      decoration: BoxDecoration(
        color: theme.surface,
        borderRadius: BorderRadius.circular(height * .02),
      ),
      child: child,
    );

    // Folders read as a 2×2 grid of their content, like a console group. The
    // bottom-right cell holds the child count instead of a fourth artwork.
    Widget cell(int i) {
      if (i < artworks.length) return image(artworks[i]);
      if (i == 3 && badge != null) {
        return surface(
          Center(
            child: Text(
              badge,
              style: TextStyle(
                color: theme.onSurface,
                fontSize: height * .12,
                fontWeight: FontWeight.w800,
                height: 1,
              ),
            ),
          ),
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

  Widget _placeholder() {
    final hash = entry.title.codeUnits.fold<int>(0, (a, c) => a + c);
    final hue = ((hash * 37) % 360).toDouble();
    final top = HSVColor.fromAHSV(1, hue, .55, .62).toColor();
    final bottom = HSVColor.fromAHSV(1, (hue + 24) % 360, .7, .36).toColor();
    final initial = entry.title.isEmpty
        ? '?'
        : entry.title.characters.first.toUpperCase();

    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [top, bottom],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Text(
              initial,
              style: TextStyle(
                color: Colors.white.withValues(alpha: .95),
                fontSize: height * .44,
                fontWeight: FontWeight.w800,
                height: 1,
              ),
            ),
          ),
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
              style: TextStyle(
                color: Colors.white.withValues(alpha: .85),
                fontSize: height * .075,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class TileBadge extends StatelessWidget {
  const TileBadge({super.key, required this.text, required this.fontSize});

  final String text;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .62),
        borderRadius: BorderRadius.circular(fontSize * .35),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: fontSize * .5,
          vertical: fontSize * .25,
        ),
        child: Text(
          text,
          style: TextStyle(
            color: Colors.white,
            fontSize: fontSize,
            fontWeight: FontWeight.w800,
            letterSpacing: fontSize * .04,
            height: 1,
          ),
        ),
      ),
    );
  }
}

/// Pill on the retained session's tile: paused for a local application,
/// streaming for a Moonlight client that keeps running.
class SessionIndicator extends StatelessWidget {
  const SessionIndicator({
    super.key,
    required this.remote,
    required this.fontSize,
  });

  final bool remote;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final scope = context.launcher;
    final theme = scope.theme;
    return DecoratedBox(
      key: const ValueKey('retained-session-indicator'),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .72),
        borderRadius: BorderRadius.circular(fontSize),
        border: Border.all(color: theme.accent.withValues(alpha: .8)),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: fontSize * .6,
          vertical: fontSize * .35,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              remote ? Icons.cast_connected_rounded : Icons.pause_rounded,
              color: theme.accent,
              size: fontSize * 1.3,
            ),
            SizedBox(width: fontSize * .35),
            Text(
              scope.strings.text(remote ? 'Active stream' : 'Paused'),
              style: TextStyle(
                color: Colors.white,
                fontSize: fontSize,
                fontWeight: FontWeight.w800,
                height: 1,
              ),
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
    final theme = context.launcher.theme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: .62),
        shape: BoxShape.circle,
      ),
      child: Padding(
        padding: EdgeInsets.all(size * .22),
        child: Icon(Icons.star_rounded, color: theme.accent, size: size),
      ),
    );
  }
}
