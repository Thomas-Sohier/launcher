// Small pills drawn over a tile, driven by `HomeStyle` tokens.

import 'package:launcher_ui/src/theme/filled_icons.dart';
import 'package:launcher_ui/src/theme/launcher_style.dart';
import 'package:launcher_ui/src/theme/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

class TileBadge extends StatelessWidget {
  const TileBadge({super.key, required this.text, required this.size});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final home = context.style.home;
    return DecoratedBox(
      decoration: home.badge(size),
      child: Padding(
        padding: home.badgePadding(size),
        child: Text(text, style: home.pillText(size, spaced: true)),
      ),
    );
  }
}

/// Pill on the retained session's tile: the local application is paused.
class SessionIndicator extends StatelessWidget {
  const SessionIndicator({super.key, required this.label, required this.size});

  final String label;
  final double size;

  @override
  Widget build(BuildContext context) {
    final style = context.style;
    final home = style.home;
    return DecoratedBox(
      key: const ValueKey('retained-session-indicator'),
      decoration: home.sessionIndicator(size),
      child: Padding(
        padding: home.sessionPadding(size),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              LucideIcons.pause,
              color: style.colors.accent,
              size: home.sessionIconSize(size),
            ),
            SizedBox(width: home.sessionIconGap(size)),
            Text(label, style: home.pillText(size)),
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
    final style = context.style;
    final home = style.home;
    return DecoratedBox(
      decoration: home.favoriteStar,
      child: Padding(
        padding: EdgeInsets.all(home.favoriteStarPadding(size)),
        child: Icon(
          FilledIcons.favorite,
          color: style.colors.accent,
          size: size,
        ),
      ),
    );
  }
}
