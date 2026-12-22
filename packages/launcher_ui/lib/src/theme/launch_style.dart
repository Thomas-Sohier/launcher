// Metrics and surfaces of the full-screen launch screen, at the screen's unit
// (the modal unit: screen height times the interface size).

import 'package:flutter/widgets.dart';
import 'package:launcher_ui/src/theme/launcher_colors.dart';

@immutable
class LaunchStyle {
  const LaunchStyle(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  // --- Layout ---------------------------------------------------------------

  /// Around the centred composition; the hint bar uses the same sides.
  EdgeInsets get contentPadding =>
      EdgeInsets.fromLTRB(80 * unit, 40 * unit, 80 * unit, 0);
  EdgeInsets get hintsPadding =>
      EdgeInsets.symmetric(horizontal: 56 * unit, vertical: 26 * unit);
  double get hintGap => 40 * unit;

  /// The artwork keeps its own ratio inside this box.
  double get artworkMaxWidth => 880 * unit;
  double get artworkMaxHeight => 500 * unit;

  double get titleMaxWidth => 1200 * unit;
  double get titleGap => 34 * unit;
  double get progressGap => 20 * unit;
  double get statusGap => 14 * unit;
  double get profileGap => 18 * unit;

  /// Reserved even when empty: the profile arrives after the first frame and
  /// may not move the composition.
  double get profileHeight => 46 * unit;

  /// Glyph of the message standing in the hint bar.
  double get messageIconSize => 26 * unit;

  EdgeInsets get profilePadding => EdgeInsets.symmetric(horizontal: 24 * unit);

  // --- Progress indicator ---------------------------------------------------

  double get progressWidth => 300 * unit;
  double get progressHeight => 4 * unit;

  /// Length of the moving segment, as a fraction of the track.
  final double progressSegment = .34;
  final Duration progressPeriod = const Duration(milliseconds: 1500);

  /// Passes left once the application has the screen (12 s).
  final int progressRunOutPasses = 8;

  // --- Motion ---------------------------------------------------------------

  /// Size of the artwork when the screen comes in, settling to 1.
  final double entranceScale = .94;

  // --- Backdrop -------------------------------------------------------------

  /// Width in pixels of the picture the backdrop is blurred at: it is blown up
  /// to the screen, which softens it further at no cost.
  final int backdropWidth = 128;
  final double backdropSigma = 4;

  // --- Surfaces -------------------------------------------------------------

  /// Darkening over the backdrop, denser towards the text and the hints.
  BoxDecoration get shade => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      stops: const [0, .55, 1],
      colors: [
        colors.shadow.withValues(alpha: .42),
        colors.shadow.withValues(alpha: .6),
        colors.shadow.withValues(alpha: .84),
      ],
    ),
  );

  BorderRadius get artworkBorder => BorderRadius.circular(18 * unit);

  /// Soft shadow lifting the artwork off the backdrop.
  BoxDecoration get artworkShadow => BoxDecoration(
    borderRadius: artworkBorder,
    boxShadow: [
      BoxShadow(
        color: colors.shadow.withValues(alpha: .6),
        blurRadius: 56 * unit,
        offset: Offset(0, 22 * unit),
      ),
    ],
  );

  /// Pill around the performance profile summary.
  BoxDecoration get profilePill => BoxDecoration(
    color: colors.onSurface.withValues(alpha: .12),
    borderRadius: BorderRadius.circular(profileHeight / 2),
  );

  /// Track under the moving segment of the progress indicator.
  Color get progressTrack => colors.onSurface.withValues(alpha: .18);
}
