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

  /// [unit], or less so that a panel of [designHeight] fits the screen
  /// [height].
  static double fitting(double unit, double height, double designHeight) {
    final fit = height / designHeight;
    return fit < unit ? fit : unit;
  }

  /// A dialog around a QR code, its texts on two more lines than usual.
  static const double qrDialogHeight = 900;

  // --- Panel ----------------------------------------------------------------

  double get panelWidth => 620 * unit;

  /// The quick menu's side panel, wide enough for the left tab rail and rows.
  double get sidePanelWidth => 620 * 1.24 * unit;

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

  /// Glyph in a panel header.
  double get headerIconSize => 30 * unit * 1.6;
  double get headerIconGap => 34 * unit * .6;
  double get titleGap => 6 * unit;

  /// Scrolling text of a dialog (release notes): its height, short enough for
  /// a 720p screen, and what one press of the d-pad moves.
  double get notesMaxHeight => 420 * unit;
  double get notesScrollStep => 120 * unit;

  /// Side of a QR code, margin included: read at arm's length on a console
  /// screen, and short enough for a 720p one.
  double get qrCodeSize => 320 * unit;

  // --- Items ----------------------------------------------------------------

  double get itemHeight => 84 * unit;
  double get itemIconSize => 30 * unit;
  double get itemIconGap => 34 * unit * .7;

  /// Space around a focus-framed row.
  EdgeInsets get itemMargin =>
      EdgeInsets.symmetric(horizontal: 14 * unit, vertical: 14 * unit * .3);

  /// Inside a row of fixed height.
  EdgeInsets get itemPadding => EdgeInsets.symmetric(horizontal: 34 * unit);

  /// Gap between buttons in the hints row.
  double get hintGap => 34 * unit;

  /// A "label: value" line of the Options details view.
  EdgeInsets get detailLinePadding =>
      EdgeInsets.symmetric(horizontal: 34 * unit, vertical: 14 * unit * .35);
  double get detailLabelWidth => 620 * unit * .3;

  // --- Quick menu -----------------------------------------------------------

  /// Compact header: everything below must fit a 720p screen.
  EdgeInsets get quickHeaderPadding =>
      EdgeInsets.fromLTRB(26 * unit, 10 * unit, 26 * unit, 10 * unit);
  double get quickHeaderIconSize => 34 * unit;

  /// Matches [quickHeaderPadding] horizontally so cards align cleanly with the
  /// header, while keeping vertical clearance below the header rule.
  EdgeInsets get quickBodyPadding =>
      EdgeInsets.fromLTRB(26 * unit, 16 * unit, 26 * unit, 12 * unit);

  /// Around a focus-framed quick row: leaves room for the outer focus halo.
  EdgeInsets get quickRowMargin =>
      EdgeInsets.symmetric(horizontal: 22 * unit, vertical: 6 * unit);
  EdgeInsets get quickRowPadding =>
      EdgeInsets.symmetric(horizontal: 16 * unit, vertical: 5 * unit);

  /// Height of the line holding icon, label and value.
  double get quickLineHeight => 36 * unit;
  double get quickRowIconSize => 24 * unit;
  double get quickRowIconGap => 14 * unit;

  /// Full-height 1-line slider bar (Brightness, Volume, TDP, GPU, Sharpness…).
  double get quickBarHeight => 46 * unit;
  EdgeInsets get quickBarPadding => EdgeInsets.symmetric(horizontal: 16 * unit);
  double get quickBarDetailGap => 5 * unit;

  double get sliderGap => 6 * unit;
  double get sliderHeight => 8 * unit;

  /// Compact 1-line horizontal pill tiles (radios, controller sensors).
  double get tileHeight => 42 * unit;
  double get tileIconSize => 20 * unit;
  EdgeInsets get tilePadding => EdgeInsets.symmetric(horizontal: 10 * unit);
  double get tileGap => 10 * unit;
  double get tileLabelGap => 7 * unit;

  /// Vertical separation between logical groups in the quick menu.
  double get quickGroupGap => 8 * unit;

  /// Width of the label column left of the segmented control.
  double get modeLabelWidth => 112 * unit;
  double get segmentHeight => 34 * unit;
  EdgeInsets get segmentTrackPadding => EdgeInsets.all(3 * unit);

  /// Minimum and maximum widths of a picker value, so the chevrons stay stable
  /// without stealing width from the row label.
  double get pickerValueWidth => 116 * unit;
  double get pickerValueMaxWidth => 200 * unit;
  EdgeInsets get pickerPillPadding =>
      EdgeInsets.symmetric(horizontal: 6 * unit, vertical: 3 * unit);
  double get pickerChevronSize => 22 * unit;

  /// Compact toggle switch inside a quick menu row.
  double get quickToggleWidth => 48 * unit;
  double get quickToggleHeight => 26 * unit;
  double get quickToggleInset => 3 * unit;
  double get quickToggleKnobSize => quickToggleHeight - quickToggleInset * 2;

  EdgeInsets get sectionPadding =>
      EdgeInsets.fromLTRB(26 * unit, 12 * unit, 26 * unit, 8 * unit);

  /// Compact header strip for the game/default profile and resource usage.
  EdgeInsets get quickProfilePadding =>
      EdgeInsets.fromLTRB(26 * unit, 10 * unit, 26 * unit, 6 * unit);

  /// Card wrapping standalone info/warnings in sub-menus or Graphics tab.
  EdgeInsets get quickInfoMargin =>
      EdgeInsets.fromLTRB(22 * unit, 4 * unit, 22 * unit, 8 * unit);
  EdgeInsets get quickInfoPadding =>
      EdgeInsets.symmetric(horizontal: 16 * unit, vertical: 9 * unit);

  /// Full-width recessed section wrapping expanded Advanced or Graphics engine
  /// controls.
  EdgeInsets get quickAdvancedMargin => EdgeInsets.only(top: 8 * unit);
  EdgeInsets get quickAdvancedPadding =>
      EdgeInsets.symmetric(vertical: 8 * unit);
  EdgeInsets get quickAdvancedRuleMargin =>
      EdgeInsets.symmetric(horizontal: 22 * unit, vertical: 6 * unit);

  /// Active pipeline micro-bar at the top of the Graphics tab.
  EdgeInsets get quickPipelineMargin =>
      EdgeInsets.fromLTRB(22 * unit, 0, 22 * unit, 10 * unit);
  EdgeInsets get quickPipelinePadding =>
      EdgeInsets.symmetric(horizontal: 14 * unit, vertical: 8 * unit);
  double get quickPipelineGap => 8 * unit;
  double get quickPipelineArrowSize => 18 * unit;

  /// Spacing inside a graphics engine accordion header (title + role subtitle).
  double get quickAccordionSubtitleGap => 2 * unit;
  double get quickAccordionSummaryGap => 10 * unit;

  /// The game's consumption, under its profile header.
  EdgeInsets get usagePadding => EdgeInsets.only(top: 4 * unit);
  EdgeInsets get chipPadding =>
      EdgeInsets.symmetric(horizontal: 12 * unit, vertical: 2 * unit);

  /// The collapsed brightness / volume / radios summary.
  EdgeInsets get summaryPadding =>
      EdgeInsets.fromLTRB(22 * unit, 0, 22 * unit, 8 * unit);
  EdgeInsets get summaryPillPadding =>
      EdgeInsets.symmetric(horizontal: 16 * unit, vertical: 8 * unit);
  double get summaryIconSize => 20 * unit;
  double get summaryGap => 20 * unit;

  // --- Guide panel ----------------------------------------------------------

  /// Sleek left-docked Guide drawer width (~31–35 % of 16:9 / 16:10 screens).
  double get guidePanelWidth => 600 * unit;

  /// Tighter than a dialog: six rows and the header fit a 720-unit screen
  /// (interface at 150 % on the Legion Go).
  EdgeInsets get guideHeaderPadding =>
      EdgeInsets.symmetric(horizontal: 28 * unit, vertical: 20 * unit);
  EdgeInsets get guideBodyPadding =>
      EdgeInsets.symmetric(horizontal: 28 * unit, vertical: 20 * unit);
  EdgeInsets get guideFooterPadding =>
      EdgeInsets.symmetric(horizontal: 28 * unit);
  double get guideFooterHeight => 58 * unit;
  double get guideHeaderGap => 18 * unit;
  double get guideRowGap => 10 * unit;
  double get guideDividerGap => 12 * unit;
  EdgeInsets get guideRowPadding =>
      EdgeInsets.symmetric(horizontal: 18 * unit, vertical: 14 * unit);
  double get guideItemHeight => 72 * unit;

  /// Cover of the paused application in the header, and its icon fallback.
  double get coverSize => 76 * unit;
  double get coverIconSize => 46 * unit;

  /// Translucent left drawer surface with crisp right hairline divider and
  /// soft elevation shadow.
  BoxDecoration get guideDrawer => BoxDecoration(
    color: colors.bgDrawer,
    border: Border(
      right: BorderSide(
        color: colors.borderHairline,
        width: unit.clamp(1.0, 2.0),
      ),
    ),
    boxShadow: [
      BoxShadow(
        color: colors.shadow.withValues(alpha: .55),
        blurRadius: 48 * unit,
        offset: Offset(16 * unit, 0),
      ),
    ],
  );

  /// Subtle hairline border framing the paused cover thumbnail.
  BoxDecoration get guideCoverFrame => BoxDecoration(
    borderRadius: BorderRadius.circular(10 * unit),
    border: Border.all(
      color: colors.borderHairline,
      width: unit.clamp(1.0, 2.0),
    ),
  );

  /// Action row inside the Guide drawer: dark translucent card without an
  /// interior box-shadow bleed (focus outline is painted cleanly outside by
  /// [FocusFrame]).
  BoxDecoration guideRow({required bool focused}) => BoxDecoration(
    color: focused ? colors.cardHover : colors.cardIdle,
    borderRadius: BorderRadius.circular(10 * unit),
    border: focused
        ? null
        : Border.all(color: colors.borderSubtle, width: unit.clamp(1.0, 2.0)),
  );

  // --- In-game status strip -------------------------------------------------

  EdgeInsets get stripPadding =>
      EdgeInsets.symmetric(horizontal: 28 * unit, vertical: 13 * unit);
  double get stripGap => 20 * unit;
  double get stripGlyphSize => 20 * unit;

  /// Clock and battery figures: [base] at the strip's size.
  TextStyle stripText(TextStyle base) => base.copyWith(fontSize: 20 * unit);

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

  double get quickRailWidth => 62 * unit;
  double get quickRailButtonSize => 44 * unit;
  double get quickRailIconSize => 22 * unit;
  double get quickRailGap => 12 * unit;
  EdgeInsets get quickRailPadding => EdgeInsets.symmetric(vertical: 14 * unit);
  EdgeInsets get quickRailShoulderPadding =>
      EdgeInsets.symmetric(horizontal: 8 * unit, vertical: 4 * unit);
  EdgeInsets get quickTabsMargin =>
      EdgeInsets.fromLTRB(22 * unit, 0, 22 * unit, 12 * unit);
  double get quickTabHeight => 34 * unit;
  EdgeInsets get perfCardPadding => EdgeInsets.all(16 * unit);
  EdgeInsets get perfBodyPadding =>
      EdgeInsets.fromLTRB(22 * unit, 0, 22 * unit, 12 * unit);
  double get perfCardGap => 12 * unit;
  double get perfLineGap => 8 * unit;
  double get perfCoreBarHeight => 34 * unit;
  double get perfCoreBarGap => 4 * unit;

  // --- Motion ---------------------------------------------------------------
}
