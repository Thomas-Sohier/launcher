// Text roles, named by what the text is for and already scaled.
//
// Sizes come from the Material [TextTheme] of the theme (the 1080p reference,
// see LauncherTheme); a role picks one of them, a weight and a colour and
// multiplies the size by the screen's unit. A widget takes a role as is, or
// changes only its colour for a state (`copyWith(color: colors.accent)`):
// no `fontSize`, `fontWeight` or `TextStyle(` outside the theme layer.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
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

  /// Item of a modal menu (Guide, Power, Options…).
  late final TextStyle menuItem = role(
    textTheme.titleLarge,
    colors.onSurface,
    weight: FontWeight.w700,
  );

  /// Secondary line of a modal menu item.
  late final TextStyle itemDetail = role(textTheme.bodyMedium, colors.muted);

  /// Row of a Settings list, sidebar entry, folder row.
  late final TextStyle listItem = role(
    textTheme.titleLarge,
    colors.onSurface,
    weight: FontWeight.w600,
  );

  /// [listItem] in the secondary colour.
  late final TextStyle listItemMuted = listItem.copyWith(color: colors.muted);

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

  /// Value at the end of a quick menu row, read at a glance.
  late final TextStyle quickValue = role(
    textTheme.titleLarge,
    colors.onSurface,
    weight: FontWeight.w600,
    scale: .84,
  ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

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

  /// Zone heading of the Settings sidebar (upper-case).
  late final TextStyle sidebarSectionLabel = role(
    textTheme.bodyMedium,
    colors.muted,
    weight: FontWeight.w700,
    letterSpacing: 1.2 * unit,
  );

  // --- Captions and chips --------------------------------------------------

  /// Small secondary line (device path, last activity).
  late final TextStyle caption = role(textTheme.bodyMedium, colors.muted);

  /// [caption] in a fixed-width face (paths, identifiers).
  late final TextStyle captionMono = caption.copyWith(fontFamily: 'monospace');

  /// Label of a status chip; the tone is set by the caller's colour.
  late final TextStyle chipLabel = role(
    textTheme.bodyMedium,
    colors.onSurface,
    weight: FontWeight.w700,
  );

  /// Label of a key or button indicator.
  late final TextStyle keyLabel = role(
    textTheme.bodyMedium,
    colors.onSurface,
    weight: FontWeight.w800,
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

  // --- Controller hints ----------------------------------------------------

  /// Letter inside a round controller glyph (`A`, `B`, …).
  late final TextStyle hintGlyph = role(
    textTheme.bodyMedium,
    colors.background,
    weight: FontWeight.w800,
    scale: .92,
  ).copyWith(height: 1);

  /// Letters inside a shoulder-button glyph (`ZL`, `R`, …).
  late final TextStyle hintGlyphWide = hintGlyph.copyWith(
    fontSize: (textTheme.bodyMedium!.fontSize ?? 16) * unit * .78,
  );

  /// The toast message: no underline without a Scaffold above it.
  late final TextStyle toast = bodyStrong.copyWith(
    fontFamily: LauncherTheme.fontFamily,
    decoration: TextDecoration.none,
  );

  // --- Console design-system roles (aligned to 1080p reference scale) -------

  /// Screen title (`33 px` at 1080p, w700, tight tracking).
  late final TextStyle consoleScreenTitle = role(
    textTheme.headlineSmall,
    colors.onSurface,
    weight: FontWeight.w700,
    letterSpacing: -0.3 * unit,
  );

  /// Top bar title (`25 px` at 1080p, w700).
  late final TextStyle consoleTopBarTitle = role(
    textTheme.bodyLarge,
    colors.onSurface,
    weight: FontWeight.w700,
    scale: 1.14,
  );

  /// Interactive row label (`22 px` at 1080p, w600 — matches `listItem`).
  late final TextStyle consoleRowLabel = role(
    textTheme.bodyLarge,
    colors.rowLabel,
    weight: FontWeight.w600,
  );

  /// Interactive row description (`17 px` at 1080p, w500).
  late final TextStyle consoleRowDescription = role(
    textTheme.bodyMedium,
    colors.muted,
    weight: FontWeight.w500,
    scale: 0.85,
  );

  /// Sentence-case muted section header (`17.5 px` at 1080p, w700).
  late final TextStyle consoleSectionLabel = role(
    textTheme.bodyMedium,
    colors.muted,
    weight: FontWeight.w700,
    letterSpacing: 0.3 * unit,
    scale: 0.88,
  );

  /// Numeric or active status value (`20 px` at 1080p, w700, tabular).
  late final TextStyle consoleValue = role(
    textTheme.bodyMedium,
    colors.accent,
    weight: FontWeight.w700,
  ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// Quick tile label (`19 px` at 1080p, w600).
  late final TextStyle consoleTileLabel = role(
    textTheme.bodyMedium,
    colors.rowLabel,
    weight: FontWeight.w600,
    scale: 0.95,
  );

  /// Quick tile status (`15 px` at 1080p, w600).
  late final TextStyle consoleTileStatus = role(
    textTheme.bodyMedium,
    colors.textSubtle,
    weight: FontWeight.w600,
    scale: 0.75,
  );

  /// Segmented control option label (`17.5 px` at 1080p, w600).
  late final TextStyle consoleSegmentLabel = role(
    textTheme.bodyMedium,
    colors.segmentInactiveText,
    weight: FontWeight.w600,
    scale: 0.88,
  );

  /// Secondary mono-style subtitle (tabular, e.g. WireGuard `tunnel · ip`).
  late final TextStyle consoleSubtitleMono = role(
    textTheme.bodyMedium,
    colors.muted,
    weight: FontWeight.w500,
    scale: 0.8,
  ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  /// Controller glyph label (`16 px` at 1080p, w800).
  late final TextStyle consoleGlyphLabel = role(
    textTheme.bodyMedium,
    colors.onSurface,
    weight: FontWeight.w800,
    scale: 0.8,
  ).copyWith(height: 1);

  /// Compact shoulder glyph label (`13.5 px` at 1080p, w800).
  late final TextStyle consoleGlyphWideLabel = consoleGlyphLabel.copyWith(
    fontSize: (textTheme.bodyMedium!.fontSize ?? 20) * unit * 0.68,
  );
}
