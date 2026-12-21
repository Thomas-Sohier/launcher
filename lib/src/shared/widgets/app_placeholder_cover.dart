// Generated cover for an application without artwork: gradient derived from
// the title, centred monogram and a caption on a stable baseline.

import 'package:material_ui/material_ui.dart';

import 'package:switch_launcher/src/shared/theme/launcher_style.dart';

class AppPlaceholderCover extends StatelessWidget {
  const AppPlaceholderCover({
    super.key,
    required this.title,
    required this.height,
    this.showCaption = true,
  });

  final String title;

  /// Height of the tile the cover fills (drives type and spacing).
  final double height;
  final bool showCaption;

  @override
  Widget build(BuildContext context) {
    final home = context.style.home;
    final initial = title.isEmpty ? '?' : title.characters.first.toUpperCase();
    final inset = home.coverCaptionInset(height);
    return DecoratedBox(
      decoration: home.placeholderCoverFor(title),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          inset,
          0,
          inset,
          showCaption ? home.coverCaptionBottom(height) : 0,
        ),
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: Text(initial, style: home.tileMonogram(height)),
              ),
            ),
            if (showCaption)
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: home.tileCaption(height),
              ),
          ],
        ),
      ),
    );
  }
}
