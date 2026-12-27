// Application artwork: URI or configured path -> file, then [ArtworkImage].

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/shared/assets/asset_path.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/widgets/freeze_scope.dart';

class AppArtwork extends StatelessWidget {
  const AppArtwork({
    super.key,
    required this.artwork,
    required this.fallback,
    this.width,
    this.height,
    this.borderRadius,
    this.overlay,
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
    this.overlay,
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

  /// Drawn over the picture, never over [fallback].
  final Widget? overlay;
  final BoxFit fit;

  /// File path of a catalogue [artwork] URI; null without one.
  static String? resolve(String assetsRoot, Uri? artwork) {
    if (artwork == null) return null;
    // A URI without a scheme is relative to the configuration folder.
    return resolveAssetPath(assetsRoot, artwork.toFilePath());
  }

  String? _resolve(BuildContext context) {
    if (filePath case final path?) {
      return resolveAssetPath(context.launcher.assetsRoot, path);
    }
    return resolve(context.launcher.assetsRoot, artwork);
  }

  @override
  Widget build(BuildContext context) => TickerMode(
    // An animated image is not decoded behind a game.
    enabled: !FreezeScope.of(context),
    child: ArtworkImage(
      image: fileImage(_resolve(context)),
      fallback: fallback,
      overlay: overlay,
      width: width,
      height: height,
      borderRadius: borderRadius,
      fit: fit,
    ),
  );
}
