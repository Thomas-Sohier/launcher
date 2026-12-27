// Text roles, named by what the text is for and already scaled.
//
// Sizes come from the Material [TextTheme] of the theme (the 1080p reference,
// see LauncherTheme); a role picks one of them, a weight and a colour and
// multiplies the size by the screen's unit. A widget takes a role as is, or
// changes only its colour for a state (`copyWith(color: colors.accent)`):
// no `fontSize`, `fontWeight` or `TextStyle(` outside the theme layer.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:launcher_ui/src/theme/launcher_theme.dart';
import 'package:material_ui/material_ui.dart';

@immutable
class LauncherText {
  LauncherText(this.unit, this.colors, this.textTheme);

  final double unit;
  final LauncherColors colors;
  final TextTheme textTheme;

  /// Resolves [base] (a [TextTheme] slot) into a role: [color], optional
  /// [weight] and [letterSpacing] override the slot, the size is scaled by
  /// the unit times [scale].
  TextStyle role(
    TextStyle? base,
    Color color, {
    FontWeight? weight,
    double? letterSpacing,
    double scale = 1,
  }) {
    final style = base ?? textTheme.bodyMedium!;
    return style.copyWith(
      color: color,
      fontSize: (style.fontSize ?? 16) * unit * scale,
      fontWeight: weight ?? style.fontWeight,
      letterSpacing: letterSpacing ?? style.letterSpacing,
    );
  }

  // --- Screen and dialog titles --------------------------------------------

  /// Page title of Settings and Controllers.
  late final TextStyle screenTitle = role(
    textTheme.displaySmall,
    colors.onSurface,
    weight: FontWeight.w600,
  );

  /// Heading of a settings category.
  late final TextStyle categoryTitle = role(
    textTheme.headlineSmall,
    colors.onSurface,
    weight: FontWeight.w600,
  );

  /// [categoryTitle] of the parent in a breadcrumb.
  late final TextStyle categoryTitleMuted = categoryTitle.copyWith(
    color: colors.muted,
  );

  /// Title of a modal panel or dialog.
  late final TextStyle dialogTitle = role(
    textTheme.headlineSmall,
    colors.onSurface,
    weight: FontWeight.w700,
  );

  /// Name of the application on the launch screen.
  late final TextStyle launchTitle = role(
    textTheme.displaySmall,
    colors.onSurface,
    weight: FontWeight.w800,
    scale: 1.3,
  ).copyWith(height: 1.15);

  // --- Rows and items ------------------------------------------------------

  /// Secondary line of a modal menu item.
  late final TextStyle itemDetail = role(textTheme.bodyMedium, colors.muted);

  /// Row of a Settings list, sidebar entry, folder row.
  late final TextStyle listItem = role(
    textTheme.titleLarge,
    colors.onSurface,
    weight: FontWeight.w600,
  );

  /// Value being edited with the arrows.
  late final TextStyle valueEdit = role(
    textTheme.titleLarge,
    colors.accent,
    weight: FontWeight.w700,
  ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// Compact value beside a level (volume / brightness indicator).
  late final TextStyle menuItemValue = role(
    textTheme.titleMedium,
    colors.onSurface,
  );

  /// Label of a compact 1-line quick menu row or filled level bar.
  late final TextStyle quickRowLabel = role(
    textTheme.titleLarge,
    colors.onSurface,
    weight: FontWeight.w700,
    scale: .84,
  );

  /// Value inside a full-height quick menu level bar.
  late final TextStyle quickBarValue = role(
    textTheme.titleLarge,
    colors.onSurface,
    weight: FontWeight.w700,
    scale: .84,
  ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  // --- Running text --------------------------------------------------------

  /// Secondary line: status, description.
  late final TextStyle bodyMuted = role(textTheme.bodyLarge, colors.muted);

  /// Primary running text (hint labels).
  late final TextStyle body = role(textTheme.bodyLarge, colors.onSurface);

  /// Emphasised running text (toast message).
  late final TextStyle bodyStrong = role(
    textTheme.bodyLarge,
    colors.onSurface,
    weight: FontWeight.w700,
  );

  /// Value shown at the end of a Settings row: accent when it can be changed,
  /// [bodyMuted] otherwise.
  late final TextStyle value = role(
    textTheme.bodyLarge,
    colors.accent,
    weight: FontWeight.w600,
  ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
  late final TextStyle valueReadOnly = value.copyWith(color: colors.muted);

  /// Section label of a Settings list (upper-case).
  late final TextStyle sectionLabel = role(
    textTheme.bodyLarge,
    colors.muted,
    weight: FontWeight.w700,
    letterSpacing: 1.2 * unit,
  );

  /// Group label of the Settings sidebar (`11 px`).
  late final TextStyle sidebarSectionLabel = _console(
    11,
    colors.textSubtle,
    FontWeight.w600,
    tracking: .02,
  );

  /// Entry of the Settings sidebar (`13 px`).
  late final TextStyle sidebarItem = _console(
    13,
    colors.sidebarText,
    FontWeight.w500,
  );

  // --- Captions and chips --------------------------------------------------

  /// Small secondary line (device path, last activity).
  late final TextStyle caption = role(textTheme.bodyMedium, colors.muted);

  /// [caption] in a fixed-width face (paths, identifiers).
  late final TextStyle captionMono = caption.copyWith(
    fontFamily: LauncherTheme.monoFamily,
  );

  /// Label of a status chip; the tone is set by the caller's colour.
  late final TextStyle chipLabel = role(
    textTheme.bodyMedium,
    colors.onSurface,
    weight: FontWeight.w700,
  );

  /// Charge percentage of a controller battery badge.
  late final TextStyle badge = role(
    textTheme.bodyMedium,
    colors.onSurface,
    weight: FontWeight.w700,
    scale: .85,
  );

  /// One-line status under the input test ("Guide button detected").
  late final TextStyle status = role(
    textTheme.bodyMedium,
    colors.muted,
    weight: FontWeight.w400,
    scale: .9,
  );

  // --- Virtual keyboard ----------------------------------------------------

  /// Character drawn on a key.
  late final TextStyle keyCap = role(
    textTheme.titleLarge,
    colors.onSurface,
    weight: FontWeight.w700,
  );

  /// Word drawn on a key (`?123`, `ABC`, `OK`).
  late final TextStyle keyCapWord = role(
    textTheme.bodyLarge,
    colors.onSurface,
    weight: FontWeight.w800,
  );

  /// The text being typed, and what stands for it while it is empty.
  late final TextStyle fieldText = role(
    textTheme.titleLarge,
    colors.onSurface,
    weight: FontWeight.w600,
  );
  late final TextStyle fieldPlaceholder = fieldText.copyWith(
    color: colors.muted,
  );

  // --- Toast ---------------------------------------------------------------

  /// The toast message: no underline without a Scaffold above it.
  late final TextStyle toast = bodyStrong.copyWith(
    fontFamily: LauncherTheme.fontFamily,
    decoration: TextDecoration.none,
  );

  // --- Console roles (sizes in pixels of the 720p mock-ups) -----------------

  TextStyle _console(
    double size,
    Color color,
    FontWeight weight, {
    double tracking = 0,
    double height = 1.5,
    bool mono = false,
  }) => TextStyle(
    color: color,
    fontFamily: mono ? LauncherTheme.monoFamily : LauncherTheme.fontFamily,
    fontSize: size * mockupPixel * unit,
    fontWeight: weight,
    letterSpacing: tracking * size * mockupPixel * unit,
    height: height,
    leadingDistribution: TextLeadingDistribution.even,
    fontFeatures: mono ? const [FontFeature.tabularFigures()] : null,
  );

  /// Title of a page or of the quick menu (`18 px`, tight tracking).
  late final TextStyle consoleScreenTitle = _console(
    18,
    colors.onSurface,
    FontWeight.w600,
    tracking: -.025,
    height: 28 / 18,
  );

  /// Title of a quick menu tab (`16 px`).
  late final TextStyle quickMenuTitle = _console(
    16,
    colors.onSurface,
    FontWeight.w600,
    tracking: -.01,
  );

  /// Line under [quickMenuTitle] (`12 px`).
  late final TextStyle quickMenuSubtitle = _console(
    12,
    colors.muted,
    FontWeight.w400,
  );

  /// L / R at the ends of the quick menu's rail (`10 px`, fixed width).
  late final TextStyle quickRailKey = _console(
    10,
    colors.muted,
    FontWeight.w600,
    mono: true,
  );

  /// Live reading next to a title (`11 px`, fixed width).
  late final TextStyle quickReading = _console(
    11,
    colors.muted,
    FontWeight.w400,
    mono: true,
  );

  /// Second line of a live reading (`10 px`, fixed width).
  late final TextStyle quickReadingSmall = _console(
    10,
    colors.muted,
    FontWeight.w400,
    mono: true,
  );

  /// Name of a telemetry card (`11 px`).
  late final TextStyle quickCardTitle = _console(
    11,
    colors.textSecondary,
    FontWeight.w600,
  );

  /// Line under [consoleScreenTitle] (`12 px`).
  late final TextStyle consoleScreenSubtitle = _console(
    12,
    colors.muted,
    FontWeight.w400,
    height: 16 / 12,
  );

  /// Title of a top bar (`15 px`).
  late final TextStyle consoleTopBarTitle = _console(
    15,
    colors.onSurface,
    FontWeight.w600,
    tracking: -.025,
  );

  /// Label of a row (`13 px`).
  late final TextStyle consoleRowLabel = _console(
    13,
    colors.rowLabel,
    FontWeight.w500,
  );

  /// [consoleRowLabel], heavier (WireGuard row, card titles).
  late final TextStyle consoleRowLabelStrong = consoleRowLabel.copyWith(
    fontWeight: FontWeight.w600,
  );

  /// Description under a row label (`11 px`).
  late final TextStyle consoleRowDescription = _console(
    11,
    colors.rowDescription,
    FontWeight.w400,
  );

  /// Sentence-case section header (`11 px`).
  late final TextStyle consoleSectionLabel = _console(
    11,
    colors.muted,
    FontWeight.w600,
    tracking: .02,
  );

  /// Figure or value that can be changed (`12 px`, fixed width).
  late final TextStyle consoleValue = _console(
    12,
    colors.accent,
    FontWeight.w600,
    height: 16 / 12,
    mono: true,
  );

  /// Small figure (`11 px`, fixed width).
  late final TextStyle consoleValueSmall = _console(
    11,
    colors.accent,
    FontWeight.w600,
    mono: true,
  );

  /// Current choice, above a segmented control (`11 px`).
  late final TextStyle consoleSegmentValue = _console(
    11,
    colors.accent,
    FontWeight.w500,
  );

  /// Label of a quick tile (`12 px`).
  late final TextStyle consoleTileLabel = _console(
    12,
    colors.rowLabel,
    FontWeight.w600,
    tracking: .005,
  );

  /// Status in the corner of a quick tile (`10 px`).
  late final TextStyle consoleTileStatus = _console(
    10,
    colors.tileStatus,
    FontWeight.w600,
  );

  /// Option of a segmented control (`11 px`).
  late final TextStyle consoleSegmentLabel = _console(
    11,
    colors.segmentInactiveText,
    FontWeight.w600,
  );

  /// Fixed-width second line (`tunnel · address`, `11 px`).
  late final TextStyle consoleSubtitleMono = _console(
    11,
    colors.rowIcon,
    FontWeight.w400,
    mono: true,
  );

  /// Letter of a controller glyph (`10 px`), and of a shoulder one (`9 px`).
  late final TextStyle consoleGlyphLabel = _console(
    10,
    colors.onSurface,
    FontWeight.w700,
    height: 1,
    mono: true,
  );
  late final TextStyle consoleGlyphWideLabel = _console(
    9,
    colors.onSurface,
    FontWeight.w700,
    height: 1,
    mono: true,
  );

  /// Reading of a top bar (`11 px`, fixed width).
  late final TextStyle consoleBarFigure = _console(
    11,
    colors.textSecondary,
    FontWeight.w400,
    mono: true,
  );

  /// Remark at the left of a footer (`11 px`).
  late final TextStyle consoleFooterNote = activitySource;

  /// Total of the profile card (`14 px`, fixed width) and the line under it.
  late final TextStyle profileTotal = _console(
    14,
    colors.onSurface,
    FontWeight.w600,
    mono: true,
  );
  late final TextStyle profileCount = _console(
    11,
    colors.rowDescription,
    FontWeight.w400,
    mono: true,
  );

  /// Line of the activity card: title (`12 px`), source and time.
  late final TextStyle activityTitle = _console(
    12,
    colors.onSurface,
    FontWeight.w500,
  );
  late final TextStyle activitySource = _console(
    11,
    colors.tileStatus,
    FontWeight.w400,
  );
  late final TextStyle activityTime = _console(
    11.5,
    colors.textSecondary,
    FontWeight.w500,
    mono: true,
  );

  /// Lines of the Library and Applications pages: name of an application
  /// (`13.5 px`), its command (`10.5 px`) and figures (`11 px`), the path of a
  /// folder and the total of the catalogue (`12 px`), the way back.
  late final TextStyle applicationTitle = _console(
    13.5,
    colors.onSurface,
    FontWeight.w600,
  );
  late final TextStyle applicationCommand = _console(
    10.5,
    colors.textSubtle,
    FontWeight.w400,
    mono: true,
  );
  late final TextStyle applicationFigure = profileCount;
  late final TextStyle listCount = _console(
    11,
    colors.tileStatus,
    FontWeight.w400,
    mono: true,
  );
  late final TextStyle folderPath = _console(
    12,
    colors.rowLabel,
    FontWeight.w500,
    mono: true,
  );
  late final TextStyle catalogTotal = _console(
    12,
    colors.rowLabel,
    FontWeight.w600,
    mono: true,
  );
  late final TextStyle breadcrumbParent = _console(
    12,
    colors.textSecondary,
    FontWeight.w500,
  );
  late final TextStyle breadcrumbCurrent = _console(
    12,
    colors.onSurface,
    FontWeight.w600,
  );

  /// Message of a dialog (`12 px`).
  late final TextStyle consoleMessage = consoleScreenSubtitle.copyWith(
    height: 1.5,
  );

  /// Title of a dialog (`15 px`).
  late final TextStyle consoleHeaderTitle = _console(
    15,
    colors.onSurface,
    FontWeight.w600,
  );

  /// Name of the application a dialog is about (`16 px`), and of the paused one
  /// in the Guide (`17 px`).
  late final TextStyle consoleDialogTitle = _console(
    16,
    colors.onSurface,
    FontWeight.w600,
  );
  late final TextStyle consoleGuideTitle = _console(
    17,
    colors.onSurface,
    FontWeight.w600,
    tracking: -.01,
  );

  /// "Label: value" line of a dialog (`12 px`), and a command line.
  late final TextStyle consoleDetailLabel = consoleMessage;
  late final TextStyle consoleDetailValue = _console(
    12,
    colors.rowLabel,
    FontWeight.w500,
  );
  late final TextStyle consoleCode = _console(
    11,
    colors.rowLabel,
    FontWeight.w400,
    mono: true,
  );

  /// Words beside a controller glyph, in every footer (`11 px`).
  late final TextStyle consoleHint = _console(
    11,
    colors.rowIcon,
    FontWeight.w400,
  );

  /// Controllers: name of one (`14 px`), of a Bluetooth device (`13 px`),
  /// charge (`12 px`) and the words of a small button (`11 px`).
  late final TextStyle controllerName = _console(
    14,
    colors.onSurface,
    FontWeight.w600,
  );
  late final TextStyle bluetoothName = _console(
    13,
    colors.onSurface,
    FontWeight.w600,
  );
  late final TextStyle controllerCharge = _console(
    12,
    colors.rowLabel,
    FontWeight.w600,
    mono: true,
  );
  late final TextStyle compactButton = _console(
    11,
    colors.rowLabel,
    FontWeight.w500,
  );
  late final TextStyle compactButtonStrong = _console(
    11,
    colors.rowLabel,
    FontWeight.w600,
  );
}
