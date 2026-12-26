// Shared square cover for an application across Settings, Options, Guide and
// Switch game: renders its artwork URI or file path, falling back cleanly to
// the generated cover.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';

class ApplicationCover extends StatelessWidget {
  const ApplicationCover({
    super.key,
    required this.title,
    required this.size,
    this.artwork,
    this.picture,
    this.borderRadius,
  });

  final String title;

  /// Side of the square it is drawn in.
  final double size;

  /// Resolved artwork URI (catalog / running session).
  final Uri? artwork;

  /// Artwork file path, absolute or relative to the config folder.
  final String? picture;

  /// Defaults to [SettingsStyle.thumbnailRadius].
  final BorderRadius? borderRadius;

  @override
  Widget build(BuildContext context) {
    final placeholder = AppPlaceholderCover(
      title: title,
      height: size,
      showCaption: false,
    );
    final radius = borderRadius ?? context.style.settings.thumbnailRadius;
    final path = picture;
    final Widget image;
    if (artwork != null) {
      image = AppArtwork(
        artwork: artwork,
        width: size,
        height: size,
        borderRadius: radius,
        fallback: placeholder,
      );
    } else if (path != null && path.isNotEmpty) {
      image = AppArtwork.path(path: path, width: size, fallback: placeholder);
    } else {
      image = placeholder;
    }
    return ClipRRect(
      borderRadius: radius,
      child: SizedBox.square(dimension: size, child: image),
    );
  }
}
