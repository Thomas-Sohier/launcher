// Layer 5 — keeps the `CatalogTile` of each visible entry alive across
// selection moves.
//
// Moving the cursor changes `selectedIndex`/`focused`, which `TileRow` and
// `TileGrid` need for scrolling and the focus frame. The tiles themselves only
// depend on their entry, size, favourite star and session flag, so an
// identical widget instance is handed back and Flutter skips its subtree. The
// frame around a tile is kept the same way until the cursor reaches or leaves it.

import 'package:launcher_ui/launcher_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/domain/catalog_application.dart';
import 'package:switch_launcher/src/features/home/application/launch_origin_tracker.dart';
import 'package:switch_launcher/src/features/home/presentation/widgets/catalog_tile.dart';
import 'package:switch_launcher/src/shared/scope/launcher_scope.dart';

class TileCache {
  final _tiles = <String, _Cached>{};
  final _placed = <String, _Cached>{};

  Widget tile({
    required CatalogNode entry,
    required double width,
    required double height,
    required double radius,
    required bool favorite,
    required bool session,
  }) {
    final key = (width, height, radius, favorite, session);
    final cached = _tiles[entry.id];
    if (cached != null && identical(cached.entry, entry) && cached.key == key) {
      return cached.widget;
    }
    final widget = CatalogTile(
      entry: entry,
      width: width,
      height: height,
      radius: radius,
      favorite: favorite,
      session: session,
    );
    _tiles[entry.id] = _Cached(entry, key, widget);
    return widget;
  }

  /// The cached tile of [entry], placed in the stack and framed by the cursor.
  /// Cached too: a move rebuilds the frame it leaves and the one it reaches.
  Widget positioned({
    required CatalogNode entry,
    required double left,
    required double top,
    required double width,
    required double height,
    required double radius,
    required bool focused,
    required bool favorite,
    required bool session,
    LaunchOriginTracker? originTracker,
  }) {
    final key = (
      left,
      top,
      width,
      height,
      radius,
      focused,
      favorite,
      session,
      originTracker,
    );
    final cached = _placed[entry.id];
    if (cached != null && identical(cached.entry, entry) && cached.key == key) {
      return cached.widget;
    }
    final cover = tile(
      entry: entry,
      width: width,
      height: height,
      radius: radius,
      favorite: favorite,
      session: session,
    );
    final widget = Positioned(
      key: ValueKey(entry.id),
      left: left,
      top: top,
      width: width,
      height: height,
      child: Builder(
        builder: (context) {
          final home = context.style.home;
          return FocusFrame(
            active: focused,
            radius: radius,
            raise: context.style.focus.tileRaise,
            child: DecoratedBox(
              decoration: home.tileShadow(radius, selected: focused),
              child: originTracker != null
                  ? TileOriginAnchor(
                      id: entry.id,
                      tracker: originTracker,
                      child: cover,
                    )
                  : cover,
            ),
          );
        },
      ),
    );
    _placed[entry.id] = _Cached(entry, key, widget);
    return widget;
  }

  void clear() {
    _tiles.clear();
    _placed.clear();
  }
}

/// Shown in place of the tiles when there is nothing to launch.
class NoAppsMessage extends StatelessWidget {
  const NoAppsMessage({super.key, this.message});

  final String? message;

  @override
  Widget build(BuildContext context) {
    final home = context.style.home;
    return Center(
      child: Container(
        width: double.infinity,
        height: home.emptyCardHeight,
        margin: home.emptyCardMargin,
        alignment: Alignment.center,
        decoration: home.emptyCard,
        child: Text(
          message ?? context.launcher.strings.text('No apps configured'),
          style: home.emptyRow,
        ),
      ),
    );
  }
}

class _Cached {
  const _Cached(this.entry, this.key, this.widget);
  final CatalogNode entry;

  /// What the widget was built from, compared by value.
  final Record key;
  final Widget widget;
}
