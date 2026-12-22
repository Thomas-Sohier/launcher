// Corner radii shared by several components, already multiplied by the
// screen's unit. A dimension that belongs to one component (a row height, an
// icon box) is a named getter of that screen's style (settings_style.dart,
// modal_style.dart, …).

import 'package:flutter/widgets.dart';

/// Corner radii shared by the panels, rows and pills.
@immutable
class LauncherRadii {
  const LauncherRadii(this.unit);

  final double unit;

  /// Focus rows of the menus, tiles, thumbnails.
  double get small => 4 * unit;

  /// Rows of the Settings lists (a touch sharper than [small]).
  double get row => 3 * unit;

  /// Modal panels.
  double get panel => 10 * unit;

  /// Toast pill.
  double get toast => 14 * unit;

  BorderRadius get borderSmall => BorderRadius.circular(small);
  BorderRadius get borderRow => BorderRadius.circular(row);
  BorderRadius get borderPanel => BorderRadius.circular(panel);

  /// Fully rounded ends for an element [height] tall.
  BorderRadius pill(double height) => BorderRadius.circular(height / 2);
}
