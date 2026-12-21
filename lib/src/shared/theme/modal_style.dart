// Metrics of the modal surfaces — Guide, Power, Options, session switch,
// quick menu, launch notice, toast — at the screen's unit.

import 'package:flutter/widgets.dart';
import 'package:switch_launcher/src/shared/theme/launcher_colors.dart';

@immutable
class ModalStyle {
  const ModalStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  static const double referenceHeight = 1080;

  /// Unit of a modal given the screen [height] and the interface size chosen
  /// by the user.
  static double unitFor(double height, double uiScale) =>
      (height / referenceHeight).clamp(.7, 1.6) * uiScale;

  // --- Panel ----------------------------------------------------------------

  double get panelWidth => 620 * unit;

  /// The quick menu's side panel, a touch wider than a dialog.
  double get sidePanelWidth => 620 * 1.15 * unit;

  /// Header of a panel: icon, title (and subtitle).
  EdgeInsets get headerPadding =>
      EdgeInsets.symmetric(horizontal: 40 * unit, vertical: 30 * unit);

  /// Footer of a panel holding the controller hints.
  EdgeInsets get footerPadding =>
      EdgeInsets.symmetric(horizontal: 40 * unit, vertical: 30 * unit * .7);

  /// Message under the header of a dialog.
  EdgeInsets get messagePadding =>
      EdgeInsets.symmetric(horizontal: 40 * unit, vertical: 30 * unit * .8);

  /// Gap between a panel's last row (or the header rule) and its edges.
  double get itemInset => 14 * unit;

  /// Gap between a panel and the hints drawn under it.
  double get hintsGap => 30 * unit;

  /// Glyph in a panel header.
  double get headerIconSize => 30 * unit * 1.6;
  double get headerIconGap => 34 * unit * .6;
  double get titleGap => 6 * unit;

  // --- Items ----------------------------------------------------------------

  double get itemHeight => 84 * unit;
  double get itemIconSize => 30 * unit;
  double get itemIconGap => 34 * unit * .7;

  /// Space around a focus-framed row.
  EdgeInsets get itemMargin =>
      EdgeInsets.symmetric(horizontal: 14 * unit, vertical: 14 * unit * .3);

  /// Inside a row of fixed height.
  EdgeInsets get itemPadding => EdgeInsets.symmetric(horizontal: 34 * unit);

  /// Inside a row that grows with its content (quick menu).
  EdgeInsets get itemPaddingTall =>
      EdgeInsets.symmetric(horizontal: 34 * unit, vertical: 14 * unit);

  /// Gap between buttons in the hints row.
  double get hintGap => 34 * unit;

  /// A "label: value" line of the Options details view.
  EdgeInsets get detailLinePadding =>
      EdgeInsets.symmetric(horizontal: 34 * unit, vertical: 14 * unit * .35);
  double get detailLabelWidth => 620 * unit * .3;

  // --- Quick menu slider ----------------------------------------------------

  double get sliderGap => 10 * unit;
  double get sliderHeight => 8 * unit;

  // --- Quick menu tabs ------------------------------------------------------

  /// Opacity of the title of the tab that is not current.
  static const double inactiveTabOpacity = .4;

  /// Bar under the current tab's title; the other tabs keep the space.
  double get tabIndicatorHeight => 4 * unit;
  double get tabIndicatorGap => 6 * unit;

  /// Title of a tab: [base] as is when current, dimmed otherwise.
  TextStyle tabTitle(TextStyle base, {required bool active}) => active
      ? base
      : base.copyWith(
          color: (base.color ?? colors.muted).withValues(
            alpha: inactiveTabOpacity,
          ),
        );

  // --- Guide thumbnail ------------------------------------------------------

  double get thumbnailSize => 30 * unit * 1.6;
  double get thumbnailPadding => 4 * unit;
  double get thumbnailIconSize => 30 * unit * 1.2;

  // --- Launch notice --------------------------------------------------------

  double get spinnerSize => 54 * unit;

  /// Spinner stroke: fixed, not scaled with the unit.
  final double spinnerStroke = 5;
  double get noticeGap => 34 * unit;

  // --- Toast ----------------------------------------------------------------

  double get toastBottomMargin => 28 * unit;
  EdgeInsets get toastPadding =>
      EdgeInsets.symmetric(horizontal: 26 * unit, vertical: 14 * unit);
  double get toastIconSize => 26 * unit;
  double get toastIconGap => 14 * unit;
  final Duration toastEnter = const Duration(milliseconds: 200);
  final Duration toastExit = const Duration(milliseconds: 150);

  // --- Level indicator (volume / brightness OSD) ----------------------------

  /// Distance from the top-left corner, where the Legion Go's volume keys are.
  double get osdMargin => 32 * unit;
  double get osdWidth => 300 * unit;
  EdgeInsets get osdPadding =>
      EdgeInsets.symmetric(horizontal: 20 * unit, vertical: 14 * unit);
  double get osdIconSize => 26 * unit;
  double get osdGap => 14 * unit;

  // --- Motion ---------------------------------------------------------------

  final Duration animation = const Duration(milliseconds: 140);
}
