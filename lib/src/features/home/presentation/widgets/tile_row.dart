// Layer 5 — the central tile row (§5.1), the heart of the screen.
//
// Switch behaviour: selection stays at a fixed focal position; the row slides
// so the selected card is centred. Cards are landscape; the app name (and an
// optional subtitle) live *inside* the card over a bottom scrim. Neighbours
// recede in scale + opacity so exactly one card ever reads as selected. The
// focused card wears a thin white ring + subtle glow. Missing art → a coloured
// placeholder with the app's initial.

import 'dart:io';

import 'package:flutter/material.dart';

import 'package:switch_launcher/src/catalog/catalog_application.dart';
import 'package:switch_launcher/src/i18n/strings.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/layout/responsive_metrics.dart';
import 'package:switch_launcher/src/shared/theme/launcher_theme.dart';

class TileRow extends StatelessWidget {
  const TileRow({
    super.key,
    required this.entries,
    required this.selectedIndex,
    required this.metrics,
    required this.theme,
    required this.focused,
    required this.assetsRoot,
    required this.strings,
  });

  final List<CatalogNode> entries;
  final int selectedIndex;
  final ResponsiveMetrics metrics;
  final LauncherTheme theme;
  final bool focused;
  final String assetsRoot;
  final AppStrings strings;

  static const double _selectedScale = 1.0;
  static const double _adjacentScale = 0.9;
  static const double _peripheralScale = 0.82;
  static const double _adjacentOpacity = 0.88;
  static const double _peripheralOpacity = 0.55;

  static double _scaleForDistance(int d) => d == 0
      ? _selectedScale
      : d == 1
      ? _adjacentScale
      : _peripheralScale;

  static double _opacityForDistance(int d) => d == 0
      ? 1.0
      : d == 1
      ? _adjacentOpacity
      : _peripheralOpacity;

  @override
  Widget build(BuildContext context) {
    final m = metrics;
    if (entries.isEmpty) {
      return SizedBox(
        height: m.centerHeight,
        child: Center(
          child: Text(
            strings.text('No apps configured'),
            style: TextStyle(color: theme.muted, fontSize: m.titleFontSize),
          ),
        ),
      );
    }

    final step = m.tileSize + m.tileGap;
    final sel = selectedIndex.clamp(0, entries.length - 1);

    return LayoutBuilder(
      builder: (context, outer) {
        final rowHeight = outer.maxHeight;
        final centre = outer.maxWidth / 2;
        // Décalage pour centrer exactement la tuile sélectionnée
        final targetOffset = centre - (sel * step + m.tileSize / 2);
        final top = (rowHeight - m.tileHeight) / 2;

        // CULLING OPTIMIZATION :
        // Calcule combien de tuiles peuvent tenir sur l'écran pour éviter de
        // rendre les dizaines d'autres tuiles invisibles.
        final visibleRadius = (outer.maxWidth / (2 * step)).ceil() + 1;
        final minIdx = (sel - visibleRadius).clamp(0, entries.length - 1);
        final maxIdx = (sel + visibleRadius).clamp(0, entries.length - 1);

        // Ordonnancement Z : de l'extérieur vers l'intérieur pour le chevauchement
        final visibleIndices = <int>[];
        for (var i = minIdx; i <= maxIdx; i++) {
          if (i != sel) visibleIndices.add(i);
        }
        visibleIndices.sort(
          (a, b) => (b - sel).abs().compareTo((a - sel).abs()),
        );

        return ClipRect(
          clipper: const _HorizontalRowClip(),
          // L'animation anime uniquement la translation X globale.
          // Transform.translate opère au niveau Layer GPU, évitant le relayout de chaque carte.
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: targetOffset, end: targetOffset),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            builder: (context, offset, child) {
              return Transform.translate(
                offset: Offset(offset, 0),
                child: child,
              );
            },
            // On passe les tuiles en "child" pré-construit du TweenAnimationBuilder :
            // Elles ne sont PAS reconstruites à chaque tick d'animation !
            child: SizedBox(
              height: rowHeight,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final i in visibleIndices)
                    _buildTilePositioned(
                      index: i,
                      sel: sel,
                      step: step,
                      top: top,
                      m: m,
                    ),
                  // La tuile sélectionnée est placée en dernier (sommet de pile Z)
                  _buildTilePositioned(
                    index: sel,
                    sel: sel,
                    step: step,
                    top: top,
                    m: m,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTilePositioned({
    required int index,
    required int sel,
    required double step,
    required double top,
    required ResponsiveMetrics m,
  }) {
    final d = (index - sel).abs();
    return Positioned(
      key: ValueKey(entries[index].id),
      left: index * step,
      top: top,
      child: _Tile(
        entry: entries[index],
        width: m.tileSize,
        height: m.tileHeight,
        radius: m.tileRadius,
        theme: theme,
        selected: index == sel,
        focused: focused,
        scale: _scaleForDistance(d),
        opacity: _opacityForDistance(d),
        titleFontSize: m.titleFontSize,
        subtitleFontSize: m.subtitleFontSize,
        badgeFontSize: m.badgeFontSize,
        assetsRoot: assetsRoot,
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
    required this.selected,
    required this.focused,
    required this.scale,
    required this.opacity,
    required this.titleFontSize,
    required this.subtitleFontSize,
    required this.badgeFontSize,
    required this.assetsRoot,
  });

  final CatalogNode entry;
  final double width;
  final double height;
  final double radius;
  final LauncherTheme theme;
  final bool selected;
  final bool focused;
  final double scale;
  final double opacity;
  final double titleFontSize;
  final double subtitleFontSize;
  final double badgeFontSize;
  final String assetsRoot;

  static const Duration _anim = Duration(milliseconds: 240);
  static const Curve _curve = Curves.easeOutCubic;

  @override
  Widget build(BuildContext context) {
    final highlight = selected && focused;
    final iconPath = _resolvePath();
    final dpr = MediaQuery.devicePixelRatioOf(context);

    final gap = height * 0.03;
    final ringWidth = (height * 0.011).clamp(2.0, 3.0).toDouble();

    // RepaintBoundary sépare la peinture des tuiles ; le coût réel du raster
    // dépend du moteur et doit être vérifié par profilage.
    return RepaintBoundary(
      child: AnimatedScale(
        scale: scale,
        duration: _anim,
        curve: _curve,
        child: AnimatedOpacity(
          opacity: opacity,
          duration: _anim,
          curve: _curve,
          child: SizedBox(
            width: width,
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (highlight)
                  Positioned(
                    left: -gap,
                    top: -gap,
                    right: -gap,
                    bottom: -gap,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(radius + gap),
                        border: Border.all(
                          color: theme.selectionRing,
                          width: ringWidth,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.white.withValues(alpha: 0.16),
                            blurRadius: height * 0.06,
                            spreadRadius: height * 0.004,
                          ),
                        ],
                      ),
                    ),
                  ),
                Positioned.fill(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: theme.tilePlaceholder,
                      borderRadius: BorderRadius.circular(radius),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.06),
                        width: 1,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(radius),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (entry is CatalogFolder)
                            _folderPreview(entry as CatalogFolder)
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
                          _LabelOverlay(
                            title: entry.title,
                            subtitle: entry.subtitle,
                            height: height,
                            titleFontSize: titleFontSize,
                            subtitleFontSize: subtitleFontSize,
                          ),
                          if (entry.badge != null)
                            Positioned(
                              top: height * 0.06,
                              right: height * 0.06,
                              child: _Badge(
                                text: entry.badge!,
                                theme: theme,
                                fontSize: badgeFontSize,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _folderPreview(CatalogFolder folder) {
    final artworks = folder.children
        .map((child) => child.artwork)
        .whereType<Uri>()
        .take(4)
        .toList();
    if (artworks.isEmpty) {
      return Icon(
        Icons.folder,
        size: height * .45,
        color: theme.accent.withValues(alpha: .8),
      );
    }
    Widget image(Uri artwork) {
      final path = artwork.scheme == 'file'
          ? artwork.toFilePath()
          : resolveAssetPath(assetsRoot, artwork.toString());
      return Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: width.round(),
        errorBuilder: (_, __, ___) => ColoredBox(
          color: theme.tilePlaceholder,
          child: Icon(Icons.image_not_supported_outlined, color: theme.muted),
        ),
      );
    }

    Widget row(List<Uri> items) => Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 2),
          Expanded(child: image(items[i])),
        ],
      ],
    );

    return Padding(
      padding: const EdgeInsets.all(2),
      child: switch (artworks.length) {
        1 => image(artworks.first),
        2 => row(artworks),
        3 => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: image(artworks[0])),
            const SizedBox(width: 2),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: image(artworks[1])),
                  const SizedBox(height: 2),
                  Expanded(child: image(artworks[2])),
                ],
              ),
            ),
          ],
        ),
        _ => Column(
          children: [
            Expanded(child: row(artworks.take(2).toList())),
            const SizedBox(height: 2),
            Expanded(child: row(artworks.skip(2).toList())),
          ],
        ),
      },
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
    final hue = (hash * 37) % 360;
    final color = HSVColor.fromAHSV(1, hue.toDouble(), 0.35, 0.28).toColor();
    final initial = entry.title.isEmpty
        ? '?'
        : entry.title.characters.first.toUpperCase();

    return ColoredBox(
      color: color,
      child: Center(
        child: Text(
          initial,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.95),
            fontSize: height * 0.42,
            fontWeight: FontWeight.w800,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

class _LabelOverlay extends StatelessWidget {
  const _LabelOverlay({
    required this.title,
    required this.subtitle,
    required this.height,
    required this.titleFontSize,
    required this.subtitleFontSize,
  });

  final String title;
  final String? subtitle;
  final double height;
  final double titleFontSize;
  final double subtitleFontSize;

  static const _scrimGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x00000000), Color(0xB3000000)],
  );

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: DecoratedBox(
        decoration: const BoxDecoration(gradient: _scrimGradient),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            height * 0.08,
            height * 0.22,
            height * 0.08,
            height * 0.07,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: titleFontSize,
                  fontWeight: FontWeight.w700,
                  height: 1.05,
                ),
              ),
              if (subtitle != null && subtitle!.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: height * 0.02),
                  child: Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: subtitleFontSize,
                      fontWeight: FontWeight.w500,
                      height: 1.1,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.text,
    required this.theme,
    required this.fontSize,
  });

  final String text;
  final LauncherTheme theme;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final borderWidth = (fontSize * 0.09).clamp(1.0, 3.0).toDouble();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: theme.accent.withValues(alpha: 0.55),
          width: borderWidth,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: fontSize * 0.6,
          vertical: fontSize * 0.28,
        ),
        child: Text(
          text,
          style: TextStyle(
            color: theme.accent,
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            letterSpacing: fontSize * 0.02,
            height: 1.0,
          ),
        ),
      ),
    );
  }
}

class _HorizontalRowClip extends CustomClipper<Rect> {
  const _HorizontalRowClip();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, -size.height, size.width, size.height * 3);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}
