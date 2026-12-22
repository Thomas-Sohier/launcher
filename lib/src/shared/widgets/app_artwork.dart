// Application artwork: URI or configured path -> file, then [ArtworkImage].

import 'package:launcher_ui/launcher_ui.dart';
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

  String? _resolve(BuildContext context) {
    if (filePath case final path?) {
      return resolveAssetPath(context.launcher.assetsRoot, path);
    }
    final artwork = this.artwork;
    if (artwork == null) return null;
    return artwork.scheme == 'file'
        ? artwork.toFilePath()
        : resolveAssetPath(context.launcher.assetsRoot, artwork.toString());
  }

  @override
  Widget build(BuildContext context) => ArtworkImage(
    path: _resolve(context),
    fallback: fallback,
    width: width,
    height: height,
    borderRadius: borderRadius,
    fit: fit,
  );
}
