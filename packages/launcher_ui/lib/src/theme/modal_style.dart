// Metrics of the modal surfaces — Guide, Power, Options, session switch,
// quick menu, toast — at the screen's unit.

import 'package:flutter/widgets.dart';
import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:launcher_ui/src/theme/launcher_surfaces.dart';

@immutable
class ModalStyle {
  const ModalStyle(this.unit, this.colors, this._radii, this._surfaces);

  final double unit;
  final LauncherColors colors;
  final LauncherRadii _radii;
  final LauncherSurfaces _surfaces;

  /// One pixel of the 1280x720 mock-ups.
  double get _px => mockupPixel * unit;
  double get _hairline => _px.clamp(1.0, 3.0);

  /// Scale a centred dialog grows from as it comes in.
  double get entranceScale => .96;

  /// [unit], or less so that a panel of [designHeight] fits the screen
  /// [height].
  static double fitting(double unit, double height, double designHeight) {
    final fit = height / designHeight;
    return fit < unit ? fit : unit;
  }

  /// A dialog around a QR code, its texts on two more lines than usual.
  static const double qrDialogHeight = 900;

  // --- Panel ----------------------------------------------------------------

  /// A dialog, and a narrow one (Power, confirmations).
  double get panelWidth => 448 * _px;
  double get narrowPanelWidth => 384 * _px;

  /// The quick menu's side panel, wide enough for the left tab rail and rows.
  double get sidePanelWidth => 620 * 1.24 * unit;

  /// Header of a panel: icon, title (and subtitle).
  EdgeInsets get headerPadding =>
      EdgeInsets.symmetric(horizontal: 20 * _px, vertical: 16 * _px);

  /// Footer of a panel holding the controller hints.
  EdgeInsets get footerPadding =>
      EdgeInsets.symmetric(horizontal: 40 * unit, vertical: 30 * unit * .7);

  /// Sigma of the blur a dialog lays over what is behind it.
  double get backdropBlur => 8 * _px;

  /// Bar closing a centred dialog, with its hints on the right.
  double get dialogFooterHeight => 40 * _px;
  EdgeInsets get dialogFooterPadding =>
      EdgeInsets.symmetric(horizontal: 22 * _px);
  double get dialogHintGap => 28 * _px;

  /// Around the rows of a dialog, and between two of them.
  double get dialogInset => 16 * _px;
  double get dialogRowGap => 8 * _px;

  /// Message under the header of a dialog.
  EdgeInsets get messagePadding =>
      EdgeInsets.symmetric(horizontal: 20 * _px, vertical: 14 * _px);

  /// Gap between a panel's last row (or the header rule) and its edges.
  double get itemInset => 14 * unit;

  /// Glyph in a panel header.
  double get headerIconSize => 18 * _px;
  double get headerIconGap => 10 * _px;
  double get titleGap => 2 * _px;

  /// Cover leading the Options header.
  double get headerCoverSize => 48 * _px;
  double get headerCoverGap => 14 * _px;

  /// Scrolling text of a dialog (release notes): its height, short enough for
  /// a 720p screen, and what one press of the d-pad moves.
  double get notesMaxHeight => 420 * unit;
  double get notesScrollStep => 120 * unit;

  /// Side of a QR code, margin included: read at arm's length on a console
  /// screen, and short enough for a 720p one.
  double get qrCodeSize => 320 * unit;

  // --- Items ----------------------------------------------------------------

  double get itemIconSize => 16 * _px;
  double get itemIconGap => 10 * _px;

  /// Space around a focus-framed row.
  EdgeInsets get itemMargin =>
      EdgeInsets.symmetric(horizontal: 16 * _px, vertical: 4 * _px);

  /// Gap between buttons in the hints row.
  double get hintGap => 34 * unit;

  /// A "label: value" line of the Options details view.
  EdgeInsets get detailLinePadding =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 4 * _px);
  double get detailLabelWidth => 120 * _px;
  EdgeInsets get detailBoxPadding => EdgeInsets.symmetric(vertical: 10 * _px);
  EdgeInsets get detailRuleMargin =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 6 * _px);
  EdgeInsets get codePadding =>
      EdgeInsets.symmetric(horizontal: 10 * _px, vertical: 6 * _px);

  // --- Quick menu -----------------------------------------------------------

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
  double get tileGap => 10 * unit;

  double get segmentHeight => 34 * unit;
  EdgeInsets get segmentTrackPadding => EdgeInsets.all(3 * unit);

  /// Compact toggle switch inside a quick menu row.
  double get quickToggleWidth => 48 * unit;
  double get quickToggleHeight => 26 * unit;
  double get quickToggleInset => 3 * unit;
  double get quickToggleKnobSize => quickToggleHeight - quickToggleInset * 2;

  double get quickPipelineArrowSize => 12 * _px;

  /// The game's consumption, under its profile header.
  EdgeInsets get usagePadding => EdgeInsets.only(top: 4 * unit);
  EdgeInsets get chipPadding =>
      EdgeInsets.symmetric(horizontal: 12 * unit, vertical: 2 * unit);

  // --- Guide panel ----------------------------------------------------------

  /// Left drawer: 38 % of [screenWidth], within the mock-up's bounds.
  double guidePanelWidth(double screenWidth) =>
      (screenWidth * .38).clamp(320 * _px, 440 * _px);

  EdgeInsets get guideHeaderPadding => EdgeInsets.all(16 * _px);
  EdgeInsets get guideBodyPadding => EdgeInsets.all(16 * _px);
  EdgeInsets get guideFooterPadding =>
      EdgeInsets.symmetric(horizontal: 22 * _px);
  double get guideFooterHeight => 40 * _px;
  double get guideHeaderGap => 14 * _px;
  double get guideRowGap => 8 * _px;

  /// Around the rule between two groups of rows.
  double get guideDividerGap => 12 * _px;

  /// Cover of the paused application in the header.
  double get coverSize => 56 * _px;
  double get coverRadius => _radii.lg;
  BorderRadius get coverCorners => _radii.borderLg;

  /// Translucent left drawer surface with crisp right hairline divider and
  /// soft elevation shadow.
  BoxDecoration get guideDrawer => BoxDecoration(
    color: colors.bgDrawer,
    border: Border(
      right: BorderSide(color: colors.borderHairline, width: _hairline),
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
  BoxDecoration get guideCoverFrame => _surfaces.surfaceOutline(coverCorners);

  // --- In-game status strip -------------------------------------------------

  double get stripHeight => 36 * _px;
  EdgeInsets get stripPadding => EdgeInsets.symmetric(horizontal: 16 * _px);
  double get stripGap => 10 * _px;
  double get stripGlyphSize => 14 * _px;
  double get stripBatterySize => 16 * _px;

  /// The clock: [base] at the strip's size.
  TextStyle stripClock(TextStyle base) => base.copyWith(fontSize: 12 * _px);

  /// Rows of the "switch game" list, led by a cover.
  double get coverRowSize => 40 * _px;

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

  /// The drawer: 42 % of the screen, at most 500 px of the mock-up.
  double quickDrawerWidth(double screenWidth) =>
      (screenWidth * .42).clamp(0, 500 * _px);
  EdgeInsets get quickContentPadding =>
      EdgeInsets.symmetric(horizontal: 16 * _px, vertical: 14 * _px);

  /// Between the header, the sections and the rules around them.
  double get quickBlockGap => 14 * _px;
  double get quickFooterHeight => 40 * _px;
  EdgeInsets get quickFooterPadding =>
      EdgeInsets.symmetric(horizontal: 18 * _px);
  double get quickPipelineIconSize => 14 * _px;
  double get quickPipelineItemGap => 6 * _px;
  EdgeInsets get quickAccordionBodyPadding => EdgeInsets.all(10 * _px);
  double get quickRailWidth => 52 * _px;
  double get quickRailButtonSize => 40 * _px;
  double get quickRailIconSize => 18 * _px;
  double get quickRailGap => 10 * _px;
  EdgeInsets get quickRailPadding => EdgeInsets.symmetric(vertical: 10 * _px);
  EdgeInsets get quickRailShoulderPadding =>
      EdgeInsets.symmetric(horizontal: 6 * _px, vertical: 2 * _px);
  EdgeInsets get perfCardPadding => EdgeInsets.all(10 * _px);
  double get perfLineGap => 6 * _px;
  double get perfCoreBarHeight => 20 * _px;
  double get perfCoreBarGap => 4 * _px;
  double get perfCoreBarOpacity => .78;
  double get perfTelemetryIconSize => 12 * _px;

  // --- Motion ---------------------------------------------------------------
}
