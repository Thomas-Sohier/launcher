// Metrics of the modal surfaces — Guide, Power, Options, session switch,
// quick menu, toast — at the screen's unit.

import 'package:flutter/widgets.dart';
import 'package:launcher_ui/src/theme/launcher_colors.dart';

@immutable
class ModalStyle {
  const ModalStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  static const double referenceHeight = 1080;

  /// Unit of a modal given the screen [height] and the interface size chosen
  /// by the user.
  /// Scale a centred dialog grows from as it comes in.
  double get entranceScale => .96;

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

  // --- Quick menu -----------------------------------------------------------

  /// Compact header: everything below must fit a 720p screen.
  EdgeInsets get quickHeaderPadding =>
      EdgeInsets.symmetric(horizontal: 40 * unit, vertical: 12 * unit);
  double get quickHeaderIconSize => 36 * unit;

  /// Around a focus-framed quick row.
  EdgeInsets get quickRowMargin =>
      EdgeInsets.symmetric(horizontal: 18 * unit, vertical: 2 * unit);
  EdgeInsets get quickRowPadding =>
      EdgeInsets.symmetric(horizontal: 22 * unit, vertical: 9 * unit);

  /// Height of the line holding icon, label and value.
  double get quickLineHeight => 36 * unit;

  double get sliderGap => 6 * unit;
  double get sliderHeight => 8 * unit;

  double get tileHeight => 70 * unit;
  double get tileGap => 14 * unit;
  double get tileLabelGap => 4 * unit;

  /// Width of the label column left of the segmented control.
  double get modeLabelWidth => 130 * unit;
  double get segmentHeight => 46 * unit;
  EdgeInsets get segmentTrackPadding => EdgeInsets.all(4 * unit);

  /// Minimum width of a picker value, so the chevrons do not jump around.
  double get pickerValueWidth => 190 * unit;

  EdgeInsets get sectionPadding =>
      EdgeInsets.fromLTRB(40 * unit, 14 * unit, 40 * unit, 8 * unit);

  /// Card wrapping the game profile header and CPU/memory usage.
  EdgeInsets get quickInfoMargin =>
      EdgeInsets.fromLTRB(18 * unit, 8 * unit, 18 * unit, 4 * unit);
  EdgeInsets get quickInfoPadding =>
      EdgeInsets.symmetric(horizontal: 18 * unit, vertical: 9 * unit);
  double get quickInfoGap => 5 * unit;

  /// Full-width recessed section wrapping the expanded Advanced controls.
  EdgeInsets get quickAdvancedMargin => EdgeInsets.only(top: 10 * unit);
  EdgeInsets get quickAdvancedPadding =>
      EdgeInsets.symmetric(vertical: 8 * unit);
  EdgeInsets get quickAdvancedRuleMargin =>
      EdgeInsets.symmetric(horizontal: 18 * unit, vertical: 4 * unit);

  /// The game's consumption, under its profile header.
  EdgeInsets get usagePadding => EdgeInsets.only(top: 5 * unit);
  EdgeInsets get chipPadding =>
      EdgeInsets.symmetric(horizontal: 12 * unit, vertical: 2 * unit);

  /// The collapsed brightness / volume / radios summary.
  EdgeInsets get summaryPadding =>
      EdgeInsets.symmetric(horizontal: 40 * unit, vertical: 8 * unit);
  double get summaryIconSize => 24 * unit;
  double get summaryGap => 26 * unit;

  // --- Guide panel ----------------------------------------------------------

  /// Tighter than a dialog: six rows and the header fit a 720-unit screen
  /// (interface at 150 % on the Legion Go).
  EdgeInsets get guideHeaderPadding =>
      EdgeInsets.symmetric(horizontal: 40 * unit, vertical: 24 * unit);
  double get guideItemHeight => 72 * unit;

  /// Cover of the paused application in the header, and its icon fallback.
  double get coverSize => 96 * unit;
  double get coverIconSize => 56 * unit;

  // --- In-game status strip -------------------------------------------------

  EdgeInsets get stripPadding =>
      EdgeInsets.symmetric(horizontal: 40 * unit, vertical: 14 * unit);
  double get stripGap => 24 * unit;
  double get stripGlyphSize => 22 * unit;

  /// Clock and battery figures: [base] at the strip's size.
  TextStyle stripText(TextStyle base) => base.copyWith(fontSize: 22 * unit);

  /// Rows of the "switch game" list, led by a cover.
  double get coverRowHeight => 104 * unit;
  double get coverRowSize => 76 * unit;

  // --- Toast ----------------------------------------------------------------

  double get toastBottomMargin => 28 * unit;
  EdgeInsets get toastPadding =>
      EdgeInsets.symmetric(horizontal: 26 * unit, vertical: 14 * unit);
  double get toastIconSize => 26 * unit;
  double get toastIconGap => 14 * unit;

  // --- Level indicator (volume / brightness OSD) ----------------------------

  /// Distance from the top-left corner, where the Legion Go's volume keys are.
  double get osdMargin => 32 * unit;
  double get osdWidth => 300 * unit;
  EdgeInsets get osdPadding =>
      EdgeInsets.symmetric(horizontal: 20 * unit, vertical: 14 * unit);
  double get osdIconSize => 26 * unit;
  double get osdGap => 14 * unit;

  // --- Quick menu tabs & performance monitor --------------------------------

  EdgeInsets get quickTabsMargin =>
      EdgeInsets.fromLTRB(40 * unit, 0, 40 * unit, 10 * unit);
  double get quickTabHeight => 36 * unit;
  double get quickTabGap => 8 * unit;
  EdgeInsets get perfCardPadding => EdgeInsets.all(16 * unit);
  EdgeInsets get perfBodyPadding =>
      EdgeInsets.symmetric(horizontal: 18 * unit, vertical: 6 * unit);
  double get perfCardGap => 12 * unit;
  double get perfLineGap => 8 * unit;
  double get perfCoreBarHeight => 34 * unit;
  double get perfCoreBarGap => 4 * unit;

  // --- Motion ---------------------------------------------------------------
}
