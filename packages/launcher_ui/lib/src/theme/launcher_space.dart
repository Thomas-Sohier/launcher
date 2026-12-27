// Spacing scale shared by several components, already multiplied by the
// screen's unit. Values are read on the 1280x720 mock-ups (`12 * _px`), so
// they match the radii scale in `launcher_radii.dart`. A dimension that
// belongs to a single component stays a named getter of that screen's style.

import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class LauncherSpace {
  const LauncherSpace(this.unit);

  final double unit;

  /// One pixel of the 1280x720 mock-ups.
  double get _px => mockupPixel * unit;

  /// Tight inline gap (`4 px`).
  double get xs => 4 * _px;

  /// Compact gap between a glyph and its label (`6 px`).
  double get sm => 6 * _px;

  /// Standard gap between related controls or rows (`8 px`).
  double get md => 8 * _px;

  /// Comfortable padding or column gap (`12 px`).
  double get lg => 12 * _px;

  /// Section spacing and card padding (`16 px`).
  double get xl => 16 * _px;

  /// Wide separation between groups (`24 px`).
  double get xxl => 24 * _px;
}
