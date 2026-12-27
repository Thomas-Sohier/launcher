// Metrics and surfaces of the game configuration, full screen or inside
// Settings. Sizes are read on the 1280x720 mock-ups (`12 * _px`).

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:launcher_ui/src/theme/launcher_surfaces.dart';
import 'package:launcher_ui/src/theme/launcher_text.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class GameConfigStyle {
  const GameConfigStyle(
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

  /// Between the blocks of the column, and either side of a section rule.
  double get blockGap => 16 * _px;

  /// Between two rows of a section.
  double get rowGap => 10 * _px;

  /// Between a row and the line above it.
  double get metaGap => 4 * _px;

  /// Kept in view around the row under the cursor.
  double get scrollMargin => 24 * _px;

  /// Above each entry of the full-screen sidebar, on top of its own margin.
  double get sidebarGap => 2 * _px;

  // --- Scope strip ----------------------------------------------------------

  BoxDecoration get card => BoxDecoration(
    color: colors.chrome.withValues(alpha: .9),
    borderRadius: _radii.borderLg,
    border: Border.all(color: colors.divider, width: _surfaces.rule),
  );
  EdgeInsets get cardPadding =>
      EdgeInsets.symmetric(horizontal: 14 * _px, vertical: 10 * _px);
  double get stripHeight => 47 * _px;
  double get stripGap => 12 * _px;
  double get pillGap => 6 * _px;
  double get scopeRuleHeight => 14 * _px;
  EdgeInsets get scopeRuleMargin => EdgeInsets.symmetric(horizontal: 4 * _px);
  EdgeInsets get pillPadding => _surfaces.pillPadding;
  double get pillHeight => 25 * _px;

  BoxDecoration pill({required bool selected, required bool focused}) =>
      BoxDecoration(
        color: selected ? colors.accent : Colors.transparent,
        borderRadius: _radii.borderSm,
        border: focused ? _surfaces.consoleFocusBorder : null,
      );
  BoxDecoration button({bool focused = false}) => BoxDecoration(
    color: colors.glyphFill.withValues(alpha: .07),
    borderRadius: _radii.borderSm,
    border: focused ? _surfaces.consoleFocusBorder : null,
  );
  TextStyle pillLabel({required bool selected}) => _text.consoleSegmentLabel
      .copyWith(color: selected ? colors.accentOn : colors.segmentInactiveText);
  TextStyle get buttonLabel =>
      _text.consoleSegmentLabel.copyWith(color: colors.textSecondary);

  /// "10 overrides".
  TextStyle get figure => _text.consoleValueSmall.copyWith(
    color: colors.muted,
    fontWeight: FontWeight.w400,
  );

  // --- Tabs -----------------------------------------------------------------

  BoxDecoration get tabTrack =>
      BoxDecoration(color: colors.cardIdle, borderRadius: _radii.borderMd);
  double get tabHeight => 28 * _px;
  double get tabIconSize => 14 * _px;
  double get tabGap => 6 * _px;
  TextStyle tabCount({required bool selected}) => _text.consoleSubtitleMono
      .copyWith(color: pillLabel(selected: selected).color);

  // --- Line above a row -----------------------------------------------------

  EdgeInsets get metaPadding => EdgeInsets.symmetric(horizontal: 4 * _px);
  double get metaIconSize => 12 * _px;
  double get metaIconGap => 4 * _px;
  TextStyle get metaModified =>
      _text.consoleSegmentLabel.copyWith(color: colors.accent);
  TextStyle get metaGlobal => figure.copyWith(color: colors.textSubtle);
  TextStyle get metaInherited =>
      _text.consoleRowDescription.copyWith(color: colors.textSubtle);
  TextStyle metaAction({required bool active}) => _text.consoleRowDescription
      .copyWith(color: active ? colors.accent : colors.sidebarText);

  // --- Pipeline and warnings ------------------------------------------------

  BoxDecoration get pipeline => card.copyWith(borderRadius: _radii.borderMd);
  double get pipelineGap => 8 * _px;
  TextStyle pipelineStep({required bool active}) => _text.consoleValue.copyWith(
    color: active ? colors.accent : colors.muted,
    fontWeight: FontWeight.w500,
  );

  // --- Summary --------------------------------------------------------------

  double get tableRowHeight => 45.5 * _px;
  EdgeInsets get tableRowPadding => EdgeInsets.symmetric(horizontal: 14 * _px);
  BorderRadius get tableRadius => _radii.borderLg;
  BoxDecoration tableRow({required bool last}) => BoxDecoration(
    border: last
        ? null
        : Border(
            bottom: BorderSide(
              color: colors.dividerSoft,
              width: _surfaces.rule,
            ),
          ),
  );

  /// Drawn over the row, so that its content does not move.
  BoxDecoration get tableRowFocus => BoxDecoration(
    borderRadius: tableRadius,
    border: _surfaces.consoleFocusBorder,
  );
  TextStyle get tableLabel => _text.consoleMessage.copyWith(
    color: colors.rowLabel,
    fontWeight: FontWeight.w500,
  );
  TextStyle get tableGlobal => figure.copyWith(color: colors.tileStatus);
  TextStyle get tableValue => _text.consoleValueSmall.copyWith(
    color: colors.accent,
    fontWeight: FontWeight.w600,
  );
  double get tableGap => 12 * _px;
  double get tableButtonGap => 16 * _px;
  EdgeInsets get tableButtonPadding =>
      EdgeInsets.symmetric(horizontal: 8 * _px, vertical: 4 * _px);
  TextStyle get tableButtonLabel =>
      _text.consoleRowDescription.copyWith(color: colors.textSecondary);
}
