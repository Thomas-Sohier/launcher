// Styles of the controllers: the full screen page (Controllers & Bluetooth) and
// the card that sums them up in Settings. Rows, bars and text come from the
// console surfaces and from SettingsStyle.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class ControllersStyle {
  const ControllersStyle(this.unit, this.colors, this._radii);

  final double unit;
  final LauncherColors colors;
  final LauncherRadii _radii;

  double get _px => mockupPixel * unit;

  // --- Page ------------------------------------------------------------------

  EdgeInsets get pagePadding =>
      EdgeInsets.symmetric(horizontal: 32 * _px, vertical: 24 * _px);
  double get contentMaxWidth => 1024 * _px;

  /// Under this width the two columns are stacked.
  double get twoColumnsMinWidth => 960 * _px;
  double get columnGap => 24 * _px;

  /// Between a column's title, its cards and its notes.
  double get sectionGap => 12 * _px;

  // --- Connected controller --------------------------------------------------

  double get cardGap => 10 * _px;
  EdgeInsets get cardPadding => EdgeInsets.all(16 * _px);
  double get iconBox => 36 * _px;
  double get iconSize => 16 * _px;
  double get iconGap => 12 * _px;
  double get metaGap => 6 * _px;
  double get halvesGap => 12 * _px;
  double get halfBarGap => 4 * _px;

  /// Square behind the icon of a controller; [outlined] on the full page.
  BoxDecoration iconSquare({required bool outlined}) => BoxDecoration(
    color: colors.accentSoft,
    borderRadius: _radii.borderMd,
    border: outlined
        ? Border.all(color: colors.accentBorder, width: unit)
        : null,
  );

  // --- Bluetooth -------------------------------------------------------------

  double get deviceGap => 8 * _px;
  EdgeInsets get devicePadding =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 12 * _px);
  double get deviceActionGap => 6 * _px;
  EdgeInsets get pillPadding =>
      EdgeInsets.symmetric(horizontal: 10 * _px, vertical: 5 * _px);
  BoxDecoration get pill => BoxDecoration(
    color: colors.onSurface.withValues(alpha: .08),
    borderRadius: _radii.borderSm,
  );
  double get forgetBox => 28 * _px;
  double get forgetIconSize => 14 * _px;

  EdgeInsets get scanPadding =>
      EdgeInsets.symmetric(horizontal: 12 * _px, vertical: 7 * _px);
  double get scanGap => 6 * _px;
  double get scanIconSize => 14 * _px;

  EdgeInsets get notePadding => EdgeInsets.all(20 * _px);

  // --- Summary in Settings ---------------------------------------------------

  EdgeInsets get summaryPadding =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 10 * _px);
  EdgeInsets get footnotePadding => EdgeInsets.symmetric(horizontal: 4 * _px);

  // --- Error banner ----------------------------------------------------------

  EdgeInsets get bannerPadding => EdgeInsets.all(12 * _px);
  BoxDecoration get errorBanner => BoxDecoration(
    color: colors.alert.withValues(alpha: .12),
    border: Border.all(color: colors.alert.withValues(alpha: .5), width: unit),
    borderRadius: _radii.borderLg,
  );
  double get bannerIconGap => 8 * _px;
}
