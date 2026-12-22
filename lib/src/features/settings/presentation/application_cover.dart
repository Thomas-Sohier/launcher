// The cover of an added application on its Settings pages: its image, or the
// generated cover.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/config/config_model.dart';
import 'package:switch_launcher/src/shared/widgets/app_artwork.dart';

class ApplicationCover extends StatelessWidget {
  const ApplicationCover({super.key, required this.entry, required this.size});

  final MenuEntry entry;

  /// Side of the square it is drawn in.
  final double size;

  @override
  Widget build(BuildContext context) {
    final placeholder = AppPlaceholderCover(
      title: entry.title,
      height: size,
      showCaption: false,
    );
    final radius = context.style.settings.thumbnailRadius;
    final icon = entry.icon;
    return ClipRRect(
      borderRadius: radius,
      child: icon == null || icon.isEmpty
          ? placeholder
          : AppArtwork.path(path: icon, width: size, fallback: placeholder),
    );
  }
}
