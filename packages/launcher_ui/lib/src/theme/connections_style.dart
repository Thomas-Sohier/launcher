// Metrics and surfaces of Settings › Connections and System: cards of
// networks and devices, tables of readings. Sizes are read on the 1280x720
// mock-ups (`12 * _px`).

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:launcher_ui/src/theme/launcher_surfaces.dart';
import 'package:launcher_ui/src/theme/launcher_text.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class ConnectionsStyle {
  const ConnectionsStyle(
    this.unit,
    this.colors,
    this._text,
    this._surfaces,
    this._radii,
  );

  final double unit;
  final LauncherColors colors;
  final LauncherText _text;
  final LauncherSurfaces _surfaces;
  final LauncherRadii _radii;

  double get _px => mockupPixel * unit;

  // --- Network in use -------------------------------------------------------

  BoxDecoration activeCard({required bool focused}) => _surfaces
      .consoleCardActive(focused: focused, borderRadius: _radii.borderLg);
  EdgeInsets get activeCardPadding =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 12 * _px);
  double get activeBadgeSize => 36 * _px;
  BoxDecoration get activeBadge => BoxDecoration(
    color: colors.background.withValues(alpha: .55),
    borderRadius: _radii.borderMd,
  );
  double get iconSize => 16 * _px;
  double get columnGap => 12 * _px;
  double get titleGap => 8 * _px;

  /// Between the pieces of the second line, either side of its dots.
  double get metaGap => 6 * _px;
  double get metaIconGap => 4 * _px;
  double get metaIconSize => 12 * _px;
  double get buttonIconSize => 14 * _px;
  EdgeInsets get buttonPadding => _surfaces.primaryButtonPadding;
  BoxDecoration get button =>
      BoxDecoration(color: colors.accent, borderRadius: _radii.borderMd);
  TextStyle get buttonLabel => _text.breadcrumbCurrent.copyWith(
    color: colors.accentOn,
    fontSize: 11.5 * _px,
  );
  TextStyle get status => _text.consoleSegmentLabel.copyWith(
    color: colors.accent,
    letterSpacing: 0,
  );
  TextStyle get activeMeta =>
      _text.consoleRowDescription.copyWith(color: colors.textSecondary);
  TextStyle get activeFigure =>
      _text.consoleSubtitleMono.copyWith(color: colors.textSecondary);
  TextStyle get dot => _text.consoleRowDescription.copyWith(
    color: colors.focusOutline.withValues(alpha: .25),
  );

  // --- Lists of networks and devices ----------------------------------------

  BoxDecoration get listCard => BoxDecoration(
    color: colors.focusOutline.withValues(alpha: .03),
    borderRadius: _radii.borderLg,
    border: Border.all(color: colors.divider, width: _surfaces.rule),
  );
  EdgeInsets get linePadding =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 10 * _px);
  double get lockSize => 12 * _px;
  double get rowLockSize => _surfaces.consoleIconSize * .78;
  double get iconBadgeSize => 48 * .72 * _px;
  double get pillGap => 6 * _px;
  EdgeInsets get pillPadding => _surfaces.pillPadding;
  BoxDecoration pill({required bool active}) => BoxDecoration(
    color: active ? colors.accentSoft : colors.cardElevated,
    borderRadius: _radii.borderSm,
    border: active
        ? Border.all(color: colors.accentBorder, width: _surfaces.rule)
        : null,
  );
  TextStyle pillLabel({required bool active}) => _text.consoleSegmentLabel
      .copyWith(color: active ? colors.accent : colors.rowLabel);

  /// Message in place of a list.
  EdgeInsets get messagePadding =>
      EdgeInsets.symmetric(horizontal: 16 * _px, vertical: 20 * _px);

  /// A Wi-Fi symbol, fainter as the signal drops.
  Color signal(int percent) => percent >= 70
      ? colors.textSecondary
      : percent >= 45
      ? colors.sidebarText
      : colors.inactiveIcon;

  // --- "Refresh", at the end of a heading -----------------------------------

  EdgeInsets get headingButtonPadding =>
      EdgeInsets.symmetric(horizontal: 8 * _px, vertical: 4 * _px);
  BoxDecoration headingButton({required bool focused}) => BoxDecoration(
    borderRadius: _radii.borderSm,
    border: focused ? _surfaces.consoleFocusBorder : null,
  );
  TextStyle get headingButtonLabel =>
      _text.consoleSegmentLabel.copyWith(fontWeight: FontWeight.w500);

  // --- Page of a network ----------------------------------------------------

  double get backIconSize => 14 * _px;
  EdgeInsets get summaryPadding =>
      EdgeInsets.symmetric(horizontal: 16 * _px, vertical: 14 * _px);
  BoxDecoration summaryCard({required bool focused}) => _surfaces.consoleCard(
    focused: focused,
    borderRadius: _radii.borderLg,
    fill: colors.focusOutline.withValues(alpha: .03),
    idleBorder: colors.divider,
  );
  double get summaryBadgeSize => 40 * _px;
  double get summaryIconSize => 20 * _px;
  BoxDecoration summaryBadge({required bool active}) => BoxDecoration(
    color: active ? colors.accentSoft : colors.cardElevated,
    borderRadius: _radii.borderMd,
    border: active
        ? Border.all(color: colors.accentBorder, width: _surfaces.rule)
        : null,
  );
  TextStyle get summaryMeta => _text.activityTime.copyWith(
    color: colors.muted,
    fontFamily: _text.consoleRowDescription.fontFamily,
    fontWeight: FontWeight.w400,
  );
  TextStyle get summaryFigure => _text.activityTime.copyWith(
    color: colors.muted,
    fontWeight: FontWeight.w400,
  );
  EdgeInsets get linkButtonPadding =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 6 * _px);
  BoxDecoration linkButton({required bool connected}) => connected
      ? BoxDecoration(
          color: colors.cardElevated,
          borderRadius: _radii.borderMd,
          border: Border.all(color: colors.borderHairline),
        )
      : button;
  TextStyle linkButtonLabel({required bool connected}) => _text
      .breadcrumbCurrent
      .copyWith(color: connected ? colors.rowLabel : colors.accentOn);

  /// Between the controls of the radio section.
  double get controlGap => 10 * _px;
  EdgeInsets get noteInset => EdgeInsets.symmetric(horizontal: 4 * _px);
  TextStyle get note =>
      _text.consoleRowDescription.copyWith(color: colors.tileStatus);
  EdgeInsets get helpLinkPadding => EdgeInsets.symmetric(vertical: 1 * _px);
  BoxDecoration helpLink({required bool focused}) =>
      headingButton(focused: focused);
  double get helpGap => 8 * _px;
  TextStyle get helpLabel =>
      summaryMeta.copyWith(fontWeight: FontWeight.w500, height: 1.5);
  BoxDecoration get helpBox => BoxDecoration(
    color: colors.chrome.withValues(alpha: .9),
    borderRadius: _radii.borderMd,
    border: Border.all(color: colors.divider, width: _surfaces.rule),
  );
  TextStyle get helpText =>
      summaryMeta.copyWith(color: colors.segmentInactiveText, height: 1.625);
  TextStyle get helpNote => helpText.copyWith(color: colors.rowDescription);

  // --- Tables of readings ---------------------------------------------------

  BoxDecoration tableCard({required bool focused}) => _surfaces.consoleCard(
    focused: focused,
    borderRadius: _radii.borderLg,
    fill: colors.focusOutline.withValues(alpha: .025),
    idleBorder: colors.divider,
  );
  EdgeInsets get tableLinePadding =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 8 * _px);
  double get tableGap => 16 * _px;
  TextStyle get tableLabel => _text.consoleMessage;
  TextStyle get tableValue => _text.consoleMessage.copyWith(
    color: colors.rowLabel,
    fontWeight: FontWeight.w500,
  );
  TextStyle get tableFigure => _text.activityTime.copyWith(
    color: colors.rowLabel,
    // Same line as the texts beside it.
    height: 18 / 11.5,
  );

  /// State of a service, in the colour of its tone.
  TextStyle get serviceState => _text.consoleValueSmall;
  Color get serviceUp => colors.serviceUp;
  TextStyle get serviceDetail => note;
}
