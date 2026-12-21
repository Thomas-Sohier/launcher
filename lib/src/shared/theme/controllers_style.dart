// Styles of the Controllers screen. It shares the frame of Settings
// (SettingsStyle); what is specific to it — device cards, status chips, input
// test widgets, the controller battery badge — is here.

import 'package:material_ui/material_ui.dart';
import 'package:switch_launcher/src/shared/theme/launcher_colors.dart';

@immutable
class ControllersStyle {
  const ControllersStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  /// Banner of a failed refresh: a red a touch more saturated than
  /// [LauncherColors.danger].
  static const Color _alert = Color(0xFFFF5C6C);

  // --- Page ------------------------------------------------------------------

  EdgeInsets get pagePadding =>
      EdgeInsets.fromLTRB(52 * unit, 34 * unit, 52 * unit, 28 * unit);
  final double contentMaxWidth = 1200;
  double get bannerGap => 22 * unit;
  double get sectionGap => 28 * unit;

  /// Space under a device card or the input test panel.
  double get cardGap => 12 * unit;

  // --- Intro -----------------------------------------------------------------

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
  double get cardBatteryGap => 12 * unit;
  double get cardStatusGap => 16 * unit;
  double get cardChevronSize => 28 * unit;

  BoxDecoration get cardIconBackground => BoxDecoration(
    color: colors.accent.withValues(alpha: .14),
    borderRadius: cardBorderRadius,
  );

  // --- Status chip -----------------------------------------------------------

  /// Tone of the chip and of its dot.
  Color statusTone({required bool connected}) =>
      connected ? colors.success : colors.dangerSoft;

  /// Colour of the chip's label.
  Color statusLabel({required bool connected}) =>
      connected ? colors.successSoft : colors.dangerSoft;

  BoxDecoration statusChip(Color tone) => BoxDecoration(
    color: tone.withValues(alpha: .14),
    borderRadius: BorderRadius.circular(3),
    border: Border.all(color: tone.withValues(alpha: .5)),
  );
  EdgeInsets get statusPadding =>
      EdgeInsets.symmetric(horizontal: 14 * unit, vertical: 8 * unit);
  final double statusDotSize = 10;
  double get statusDotGap => 8 * unit;

  // --- Input test panel ------------------------------------------------------

  EdgeInsets get testMargin => EdgeInsets.only(bottom: cardGap);
  EdgeInsets get testPadding => EdgeInsets.all(22 * unit);
  BoxDecoration get testPanel => BoxDecoration(
    color: colors.surface,
    border: Border.all(color: colors.accent.withValues(alpha: .55)),
    borderRadius: cardBorderRadius,
  );
  double get testIconSize => 25 * unit;
  double get testIconGap => 12 * unit;
  double get learnBannerGap => 10 * unit;
  EdgeInsets get learnBannerPadding => EdgeInsets.all(12 * unit);
  Color get learnBannerColor => colors.accent.withValues(alpha: .12);
  double get learnBannerIconGap => 10 * unit;
  double get buttonsGap => 14 * unit;
  double get buttonSpacing => 8 * unit;
  double get reassignGap => 20 * unit;
  final double reassignIconSize = 17;
  BorderSide get reassignSide =>
      BorderSide(color: colors.accent.withValues(alpha: .7));
  double get sticksGap => 16 * unit;
  double get stickSpacing => 28 * unit;
  double get statusLineGap => 6 * unit;

  /// Colour of the "Guide button detected" line.
  Color guideDetected({required bool detected}) =>
      detected ? colors.successSoft : colors.muted;

  // --- Button and stick indicators ------------------------------------------

  final Duration indicatorAnimation = const Duration(milliseconds: 100);
  double get keyWidth => 40 * unit;
  double get keyHeight => 34 * unit;
  BoxDecoration keyCap({required bool pressed}) => BoxDecoration(
    color: pressed ? colors.accent : colors.tile,
    border: Border.all(color: pressed ? colors.accent : colors.muted),
    borderRadius: cardBorderRadius,
  );
  Color keyLabel({required bool pressed}) =>
      pressed ? colors.onAccent : colors.onSurface;

  double get stickLabelGap => 6 * unit;
  double get stickSize => 92 * unit;
  double get stickCrossLength => 78 * unit;
  double get stickKnobSize => 20 * unit;
  BoxDecoration get stickPad => BoxDecoration(
    shape: BoxShape.circle,
    color: colors.tile,
    border: Border.all(color: colors.divider),
  );
  BoxDecoration get stickKnob =>
      BoxDecoration(shape: BoxShape.circle, color: colors.accent);

  /// Thickness of the crosshair lines inside a stick pad.
  final double stickCrossWidth = 1;

  // --- Empty state and error banner -----------------------------------------

  EdgeInsets get emptyPadding =>
      EdgeInsets.symmetric(vertical: 64 * unit, horizontal: 24 * unit);
  BoxDecoration get emptyPanel => BoxDecoration(
    color: colors.tile,
    border: Border.all(color: colors.tileBorder),
    borderRadius: cardBorderRadius,
  );
  double get emptyIconSize => 64 * unit;
  double get emptyIconGap => 18 * unit;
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
