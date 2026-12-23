// Styles of the Controllers & Bluetooth screen. It shares the frame of Settings
// (SettingsStyle); what is specific to it — device cards, Bluetooth action
// cards, status chips, the controller battery badge — is here.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class ControllersStyle {
  const ControllersStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  /// Banner of a failed refresh or Bluetooth error: a red a touch more
  /// saturated than [LauncherColors.danger].
  static const Color _alert = Color(0xFFFF5C6C);

  // --- Page ------------------------------------------------------------------

  EdgeInsets get pagePadding =>
      EdgeInsets.fromLTRB(52 * unit, 34 * unit, 52 * unit, 28 * unit);
  final double contentMaxWidth = 1200;
  double get bannerGap => 22 * unit;
  double get sectionGap => 28 * unit;
  double get sectionTopGap => 34 * unit;
  double get sectionTitleGap => 18 * unit;

  /// Space under a device card.
  double get cardGap => 12 * unit;

  // --- Intro / section header ------------------------------------------------

  double get introIconSize => 38 * unit;
  double get introIconGap => 18 * unit;
  double get introTitleGap => 5 * unit;

  // --- Device card -----------------------------------------------------------

  /// Corner radius of cards and panels (not scaled with the interface).
  final double cardRadius = 4;
  BorderRadius get cardBorderRadius => BorderRadius.circular(cardRadius);
  EdgeInsets get cardPadding =>
      EdgeInsets.symmetric(horizontal: 24 * unit, vertical: 16 * unit);
  double get cardIconBox => 48 * unit;
  double get cardIconSize => 29 * unit;
  double get cardIconGap => 20 * unit;
  double get cardTextGap => 5 * unit;
  double get cardMetaGap => 8 * unit;
  double get cardBatteryGap => 12 * unit;
  double get cardStatusGap => 16 * unit;
  double get cardChevronSize => 28 * unit;
  double get spinnerSize => 22 * unit;
  final double spinnerStroke = 2.5;

  BoxDecoration get cardIconBackground => BoxDecoration(
    color: colors.accent.withValues(alpha: .14),
    borderRadius: cardBorderRadius,
  );

  BoxDecoration bluetoothIconBackground({required bool active}) =>
      BoxDecoration(
        color: (active ? colors.accent : colors.muted).withValues(alpha: .14),
        borderRadius: cardBorderRadius,
      );

  // --- Status chip -----------------------------------------------------------

  /// Tone of the chip and of its dot.
  Color statusTone({required bool connected}) =>
      connected ? colors.success : colors.dangerSoft;

  /// Colour of the chip's label.
  Color statusLabel({required bool connected}) =>
      connected ? colors.successSoft : colors.dangerSoft;

  Color get pairedTone => colors.accent;
  Color get pairedLabel => colors.accent;
  Color get availableTone => colors.muted;
  Color get availableLabel => colors.onSurface;
  Color get busyTone => colors.accent;
  Color get busyLabel => colors.accent;

  BoxDecoration statusChip(Color tone) => BoxDecoration(
    color: tone.withValues(alpha: .14),
    borderRadius: BorderRadius.circular(3),
    border: Border.all(color: tone.withValues(alpha: .5)),
  );
  EdgeInsets get statusPadding =>
      EdgeInsets.symmetric(horizontal: 14 * unit, vertical: 8 * unit);
  final double statusDotSize = 10;
  double get statusDotGap => 8 * unit;
  double get chipIconSize => 14 * unit;

  // --- Empty state and error banner -----------------------------------------

  EdgeInsets get emptyPadding =>
      EdgeInsets.symmetric(vertical: 48 * unit, horizontal: 24 * unit);
  BoxDecoration get emptyPanel => BoxDecoration(
    color: colors.tile,
    border: Border.all(color: colors.tileBorder),
    borderRadius: cardBorderRadius,
  );
  double get emptyIconSize => 56 * unit;
  double get emptyIconGap => 16 * unit;
  double get emptyTextGap => 8 * unit;

  EdgeInsets get bannerPadding => EdgeInsets.all(16 * unit);
  BoxDecoration get errorBanner => BoxDecoration(
    color: _alert.withValues(alpha: .12),
    border: Border.all(color: _alert.withValues(alpha: .5)),
    borderRadius: cardBorderRadius,
  );
  double get bannerIconGap => 12 * unit;

  // --- Battery badge ---------------------------------------------------------

  /// Badge of a controller's charge: tinted by the battery state.
  BoxDecoration batteryBadge(Color tone) => BoxDecoration(
    color: tone.withValues(alpha: .12),
    borderRadius: BorderRadius.circular(3),
    border: Border.all(color: tone.withValues(alpha: .45)),
  );
  EdgeInsets get batteryPadding =>
      EdgeInsets.symmetric(horizontal: 12 * unit, vertical: 8 * unit);
  double get batteryGlyphSize => 18 * unit;
  double get batteryGap => 10 * unit;
}
