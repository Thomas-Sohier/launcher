// Layer 5 — the central tile row (§5.1), the heart of the screen.
//
// Console behaviour: square artwork in a single row anchored on the left. The
// cursor travels freely across the visible tiles; the row only scrolls when
// the selection would leave the screen, and the last visible tile bleeds off
// the right edge. The selected application's name is written in the accent
// colour above its tile, and the focused tile wears the pulsing focus frame.
// Missing art → a coloured placeholder with the app's initial and name.

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';
import 'package:switch_launcher/src/shared/widgets/focus_frame.dart';

class TileRow extends StatefulWidget {
  const TileRow({
    super.key,
    required this.entries,
    required this.selectedIndex,
    required this.metrics,
    required this.theme,
    required this.focused,
    required this.assetsRoot,
    required this.strings,
    this.favorites = const {},
  });

  final List<CatalogNode> entries;
  final int selectedIndex;
  final ResponsiveMetrics metrics;
  final LauncherTheme theme;
  final bool focused;
  final String assetsRoot;
  final AppStrings strings;

  /// Ids pinned into the favourites row: those tiles wear a star.
  final Set<String> favorites;

  @override
  State<TileRow> createState() => _TileRowState();
}

class _TileRowState extends State<TileRow> {
  static const _scroll = Duration(milliseconds: 200);

  /// Index of the first fully visible tile; only moves when the selection
  /// would otherwise leave the screen.
  var _first = 0;

  @override
  void didUpdateWidget(covariant TileRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.entries, widget.entries)) _first = 0;
  }

  int _firstVisible(int selected, int visible) {
    var first = _first;
    if (selected < first) first = selected;
    if (selected > first + visible - 1) first = selected - visible + 1;
    return first.clamp(0, math.max(0, widget.entries.length - visible));
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics;
    final theme = widget.theme;
    final entries = widget.entries;
    if (entries.isEmpty) {
      return Center(
        child: Text(
          widget.strings.text('No apps configured'),
          style: TextStyle(color: theme.muted, fontSize: m.titleFontSize),
        ),
      );
    }

    final step = m.tileSize + m.tileGap;
    final selected = widget.selectedIndex.clamp(0, entries.length - 1);
    _first = _firstVisible(selected, m.visibleTiles);
    final first = _first;
    final from = math.max(0, first - 1);
    final to = math.min(entries.length - 1, first + m.visibleTiles + 1);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final titleWidth = math.min(width - 2 * m.safeInset, m.tileSize * 2.6);
        final titleLeft =
            (m.rowStart +
                    (selected - first) * step +
                    (m.tileSize - titleWidth) / 2)
                .clamp(m.safeInset, width - m.safeInset - titleWidth)
                .toDouble();
        final target = m.rowStart - first * step;

        return ClipRect(
          clipper: const _HorizontalRowClip(),
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: target, end: target),
            duration: _scroll,
            curve: Curves.easeOutCubic,
            builder: (context, offset, child) =>
                Transform.translate(offset: Offset(offset, 0), child: child),
            // Prebuilt child: the tiles are not rebuilt on animation ticks.
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (var i = from; i <= to; i++)
                  if (i != selected) _positioned(i, step, selected: false),
                _positioned(selected, step, selected: true),
                Positioned(
                  left: titleLeft - m.rowStart + first * step,
                  top: 0,
                  width: titleWidth,
                  height: m.titleBandHeight,
                  child: AnimatedOpacity(
                    opacity: widget.focused ? 1 : 0,
                    duration: theme.dock.animation,
                    child: _SelectedTitle(
                      node: entries[selected],
                      theme: theme,
                      strings: widget.strings,
                      metrics: m,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _positioned(int index, double step, {required bool selected}) {
    final m = widget.metrics;
    final entry = widget.entries[index];
    return Positioned(
      key: ValueKey(entry.id),
      left: index * step,
      top: m.titleBandHeight,
      width: m.tileSize,
      height: m.tileHeight,
      child: FocusFrame(
        active: selected && widget.focused,
        theme: widget.theme,
        unit: m.scale,
        radius: m.tileRadius,
        child: _Tile(
          entry: entry,
          width: m.tileSize,
          height: m.tileHeight,
          radius: m.tileRadius,
          theme: widget.theme,
          badgeFontSize: m.badgeFontSize,
          assetsRoot: widget.assetsRoot,
          favorite: widget.favorites.contains(entry.id),
        ),
      ),
    );
  }
}

class _SelectedTitle extends StatelessWidget {
  const _SelectedTitle({
    required this.node,
    required this.theme,
    required this.strings,
    required this.metrics,
  });

  final CatalogNode node;
  final LauncherTheme theme;
  final AppStrings strings;
  final ResponsiveMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final node = this.node;
    final detail = node is CatalogFolder
        ? strings.applicationCount(node.children.length)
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
                  fontWeight: FontWeight.w400,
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
          fontWeight: FontWeight.w500,
          height: 1.1,
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.entry,
    required this.width,
    required this.height,
    required this.radius,
    required this.theme,
    required this.badgeFontSize,
    required this.assetsRoot,
    required this.favorite,
  });

  final CatalogNode entry;
  final double width;
  final double height;
  final double radius;
  final LauncherTheme theme;
  final double badgeFontSize;
  final String assetsRoot;
  final bool favorite;

  @override
  Widget build(BuildContext context) {
    final iconPath = _resolvePath();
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
              _folderPreview(entry, dpr)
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
                child: _Badge(text: entry.badge!, fontSize: badgeFontSize),
              ),
            // Y pins a tile into the favourites row; the star is the only
            // trace on the tile itself (the row is duplicated above the
            // sections, like the console's favourites).
            if (favorite && entry is! CatalogFolder)
              Positioned(
                right: height * .045,
                top: height * .045,
                child: _FavoriteStar(theme: theme, size: height * .11),
              ),
          ],
        ),
      ),
    );
  }

  Widget _folderPreview(CatalogFolder folder, double dpr) {
    final badge = folder.badge;
    // Max three artworks: the last cell is reserved for the application count.
    final artworks = folder.children
        .map((child) => child.artwork)
        .whereType<Uri>()
        .take(3)
        .toList();
    final gap = height * .035;
    if (artworks.isEmpty) {
      // Nothing to preview: the folder glyph carries the count underneath.
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.folder_rounded, size: height * .36, color: theme.muted),
          if (badge != null) ...[
            SizedBox(height: height * .05),
            _Badge(text: badge, fontSize: badgeFontSize),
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
                fontWeight: FontWeight.w700,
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

  String? _resolvePath() {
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
            bottom: height * .07,
            child: Text(
              entry.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: .85),
                fontSize: height * .075,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.fontSize});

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
            fontWeight: FontWeight.w700,
            letterSpacing: fontSize * .04,
            height: 1,
          ),
        ),
      ),
    );
  }
}

class _FavoriteStar extends StatelessWidget {
  const _FavoriteStar({required this.theme, required this.size});

  final LauncherTheme theme;
  final double size;

  @override
  Widget build(BuildContext context) {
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

class _HorizontalRowClip extends CustomClipper<Rect> {
  const _HorizontalRowClip();

  // Vertical slack keeps the focus frame and its glow visible.
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, -size.height, size.width, size.height * 3);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}
