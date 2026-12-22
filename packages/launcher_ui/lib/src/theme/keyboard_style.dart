// Metrics of the virtual keyboard, at its own unit: the modal unit, lowered
// when the panel would not fit the screen (large interface on a small one).

import 'package:flutter/widgets.dart';
import 'package:launcher_ui/src/theme/launcher_colors.dart';

@immutable
class KeyboardStyle {
  const KeyboardStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  static const double _padTop = 22;
  static const double _headerHeight = 46;
  static const double _headerGap = 10;
  static const double _fieldHeight = 70;
  static const double _fieldGap = 22;
  static const double _keyHeight = 62;
  static const double _keyGap = 13;
  static const double _footerGap = 14;
  static const double _footerHeight = 46;
  static const double _padBottom = 14;

  /// Height of the panel at unit 1, for [rows] rows of keys.
  static double _designHeight(int rows) =>
      _padTop +
      _headerHeight +
      _headerGap +
      _fieldHeight +
      _fieldGap +
      rows * (_keyHeight + _keyGap) +
      _footerGap +
      _footerHeight +
      _padBottom;

  /// [modalUnit], or less so that the panel and a sliver of the screen above
  /// it fit [height].
  static double unitFor(double modalUnit, double height, {int rows = 6}) {
    final fit = height / (_designHeight(rows) + 8);
    return fit < modalUnit ? fit : modalUnit;
  }

  double get padTop => _padTop * unit;
  double get padBottom => _padBottom * unit;
  double get padSide => 40 * unit;

  /// Past this the grid stops widening (ultrawide screens).
  double get maxWidth => 1500 * unit;

  double get headerHeight => _headerHeight * unit;
  double get headerGap => _headerGap * unit;
  double get fieldHeight => _fieldHeight * unit;
  double get fieldGap => _fieldGap * unit;
  EdgeInsets get fieldPadding => EdgeInsets.symmetric(horizontal: 24 * unit);
  double get caretWidth => (3 * unit).clamp(2.0, 6.0);
  double get caretHeight => 40 * unit;

  /// Room kept between the caret and the edges of the field when it scrolls.
  double get caretMargin => 48 * unit;

  double get keyHeight => _keyHeight * unit;

  /// Half the gap between two keys, around each one: wide enough for the
  /// focus frame.
  EdgeInsets get keyPadding => EdgeInsets.all(_keyGap * unit / 2);
  EdgeInsets get keyLabelPadding => EdgeInsets.symmetric(horizontal: 6 * unit);
  double get keyIconSize => 30 * unit;

  double get footerGap => _footerGap * unit;
  double get footerHeight => _footerHeight * unit;
  double get hintGap => 30 * unit;
  double get glyphGap => 6 * unit;
}
