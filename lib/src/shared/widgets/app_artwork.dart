// Application artwork: URI -> file -> decoded at the displayed size, with a
// fallback when there is none or the file is missing (no existsSync(): the
// framework reports a missing file through errorBuilder).

import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class AppArtwork extends StatelessWidget {
  const AppArtwork({
    super.key,
    required this.artwork,
    required this.fallback,
    this.width,
    this.height,
    this.borderRadius,
    this.fit = BoxFit.cover,
  }) : filePath = null;

  /// A configured file path (absolute, or relative to the config folder).
  const AppArtwork.path({
    super.key,
    required String path,
    required this.fallback,
    this.width,
    this.height,
    this.borderRadius,
    this.fit = BoxFit.cover,
  }) : artwork = null,
       filePath = path;

  final Uri? artwork;
  final String? filePath;

  /// Displayed width: the image is decoded at this size (full size when null).
  final double? width;
  final double? height;
  final BorderRadius? borderRadius;
  final Widget fallback;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final artwork = this.artwork;
    final String path;
    if (filePath != null) {
      path = resolveAssetPath(context.launcher.assetsRoot, filePath!);
    } else if (artwork == null) {
      return _clip(fallback);
    } else {
      path = artwork.scheme == 'file'
          ? artwork.toFilePath()
          : resolveAssetPath(context.launcher.assetsRoot, artwork.toString());
    }
    final width = this.width;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return _clip(
      Image.file(
        File(path),
        fit: fit,
        width: height == null ? null : width,
        height: height,
        cacheWidth: width == null ? null : (width * dpr).round(),
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }

  Widget _clip(Widget child) => borderRadius == null
      ? child
      : ClipRRect(borderRadius: borderRadius!, child: child);
}
