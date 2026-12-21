// Application artwork: URI -> file -> decoded at the displayed size, with a
// fallback when there is none or the file is missing (no existsSync(): the
// framework reports a missing file through errorBuilder).

import 'dart:io';

import 'package:flutter/material.dart';

import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class AppArtwork extends StatelessWidget {
  const AppArtwork({
    super.key,
    required this.artwork,
    required this.width,
    required this.fallback,
    this.height,
    this.borderRadius,
    this.fit = BoxFit.cover,
  });

  final Uri? artwork;

  /// Displayed width: the image is decoded at this size.
  final double width;
  final double? height;
  final BorderRadius? borderRadius;
  final Widget fallback;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final artwork = this.artwork;
    if (artwork == null) return _clip(fallback);
    final path = artwork.scheme == 'file'
        ? artwork.toFilePath()
        : resolveAssetPath(context.launcher.assetsRoot, artwork.toString());
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return _clip(
      Image.file(
        File(path),
        fit: fit,
        width: height == null ? null : width,
        height: height,
        cacheWidth: (width * dpr).round(),
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }

  Widget _clip(Widget child) => borderRadius == null
      ? child
      : ClipRRect(borderRadius: borderRadius!, child: child);
}
