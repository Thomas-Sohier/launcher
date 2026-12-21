// Small pills drawn over a tile, driven by `HomeStyle` tokens.

import 'package:material_ui/material_ui.dart';

import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';
import 'package:switch_launcher/src/shared/theme/launcher_style.dart';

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
        child: Text(
          text,
          style: home.pillText(size, letterSpacing: size * .04),
        ),
      ),
    );
  }
}

/// Pill on the retained session's tile: the local application is paused.
class SessionIndicator extends StatelessWidget {
  const SessionIndicator({super.key, required this.size});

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
              Icons.pause_rounded,
              color: style.colors.accent,
              size: home.sessionIconSize(size),
            ),
            SizedBox(width: home.sessionIconGap(size)),
            Text(
              context.launcher.strings.text('Paused'),
              style: home.pillText(size),
            ),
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
        child: Icon(Icons.star_rounded, color: style.colors.accent, size: size),
      ),
    );
  }
}
