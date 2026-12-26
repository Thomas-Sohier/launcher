// Surfaces: the decorations shared by every screen.
//
// Fills, borders, radii and shadows are composed here once, at the screen's
// unit; a widget hands one of these to `Container(decoration: …)` or
// `DecoratedBox`. A one-off look belongs in the style of its own screen, not
// in the widget.

import 'package:launcher_ui/src/theme/launcher_colors.dart';
import 'package:launcher_ui/src/theme/launcher_radii.dart';
import 'package:material_ui/material_ui.dart';

/// What a key of the virtual keyboard is: a character, an action on the text,
/// an action that is on (shift), or the validation.
enum KeyCapTone { character, special, lit, accent }

@immutable
class LauncherSurfaces {
  const LauncherSurfaces(this.unit, this.colors);

  final double unit;
  final LauncherColors colors;

  LauncherRadii get _radii => LauncherRadii(unit);

  /// Thickness of the rules between header, list and footer: one physical
  /// pixel at the reference, at most two when scaled up.
  double get rule => unit.clamp(1.0, 2.0);

  // --- Panels ---------------------------------------------------------------

  /// Shadow under a modal panel.
  List<BoxShadow> get panelShadow => [
    BoxShadow(
      color: colors.shadow.withValues(alpha: .45),
      blurRadius: 40 * unit,
      offset: Offset(0, 12 * unit),
    ),
  ];

  /// Modal panel: Guide, Power, Options, quick menu.
  BoxDecoration get panel => BoxDecoration(
    color: colors.surface,
    borderRadius: _radii.borderPanel,
    boxShadow: panelShadow,
  );

  /// Panel docked to a screen edge (quick menu): square, shadow without
  /// offset.
  BoxDecoration get sidePanel => BoxDecoration(
    color: colors.surface,
    boxShadow: [
      BoxShadow(
        color: colors.shadow.withValues(alpha: .45),
        blurRadius: 40 * unit,
      ),
    ],
  );

  /// Light square a QR code is printed on.
  BoxDecoration get qrCode =>
      BoxDecoration(color: colors.codePaper, borderRadius: _radii.borderSmall);

  // --- Rows -----------------------------------------------------------------

  /// Row of a modal menu: lit when it holds the focus.
  BoxDecoration menuRow({required bool focused}) => BoxDecoration(
    color: focused ? colors.focusedFill : Colors.transparent,
    borderRadius: _radii.borderSmall,
  );

  /// A radio tile of the quick menu: tinted with the accent when on.
  BoxDecoration quickTile({required bool on}) => BoxDecoration(
    color: on ? colors.accentSoft : colors.tile,
    borderRadius: _radii.borderSmall,
    border: Border.all(
      color: on ? colors.accentBorder : colors.tileBorder,
      width: rule,
    ),
  );

  /// Track behind a full-height 1-line quick menu level slider.
  BoxDecoration quickSliderTrack({required bool focused}) => BoxDecoration(
    color: colors.background,
    borderRadius: _radii.borderSmall,
    border: Border.all(
      color: focused ? colors.divider : colors.tileBorder,
      width: rule,
    ),
  );

  /// Filled part of a full-height 1-line quick menu level slider.
  BoxDecoration quickSliderFill({required bool blocked}) =>
      BoxDecoration(color: blocked ? colors.divider : colors.accent);

  /// Hard-stop shader painting text/icons dark over the filled region of a
  /// [FilledLevelBar] and light over the unfilled track.
  Shader quickSliderTextShader(
    Rect bounds, {
    required double fraction,
    required bool blocked,
  }) {
    final fgFilled = blocked ? colors.onSurfaceDisabled : colors.onAccent;
    final fgEmpty = blocked ? colors.onSurfaceDisabled : colors.onSurface;
    return LinearGradient(
      colors: [fgFilled, fgFilled, fgEmpty, fgEmpty],
      stops: [0.0, fraction, fraction, 1.0],
    ).createShader(bounds);
  }

  /// Subtle pill framing a picker value (`‹ 60 ›`) in the quick menu.
  BoxDecoration quickPickerPill({required bool focused}) => BoxDecoration(
    color: focused ? colors.background : colors.tile,
    borderRadius: _radii.borderSmall,
    border: Border.all(
      color: focused ? colors.accentBorder : colors.dividerSoft,
      width: rule,
    ),
  );

  /// Compact toggle pill inside a quick menu row.
  BoxDecoration quickTogglePill({
    required bool on,
    required double height,
    bool disabled = false,
  }) => BoxDecoration(
    color: on
        ? (disabled ? colors.divider : colors.accent)
        : Colors.transparent,
    borderRadius: _radii.pill(height),
    border: Border.all(
      color: disabled
          ? colors.divider
          : on
          ? colors.accent
          : colors.controlOffBorder,
      width: rule,
    ),
  );

  /// Knob of the compact quick menu toggle pill.
  BoxDecoration quickToggleKnob({required bool on, bool disabled = false}) =>
      BoxDecoration(
        color: disabled
            ? colors.muted
            : on
            ? colors.onAccent
            : colors.controlOffKnob,
        shape: BoxShape.circle,
      );

  /// Compact summary pill when the quick menu's upper block folds.
  BoxDecoration get quickSummaryPill => BoxDecoration(
    color: colors.background,
    borderRadius: _radii.borderSmall,
    border: Border.all(color: colors.dividerSoft, width: rule),
  );

  /// Active graphics pipeline bar at the top of the Graphics tab.
  BoxDecoration get quickPipelineBar => BoxDecoration(
    color: colors.background,
    borderRadius: _radii.borderSmall,
    border: Border.all(color: colors.dividerSoft, width: rule),
  );

  /// Warning card inside the Graphics tab (e.g. double upscaling / frame gen).
  BoxDecoration get quickWarningCard => BoxDecoration(
    color: colors.danger.withValues(alpha: .14),
    borderRadius: _radii.borderSmall,
    border: Border.all(
      color: colors.danger.withValues(alpha: .55),
      width: rule,
    ),
  );

  /// Collapsed graphics engine accordion card (MAKO / OptiScaler).
  BoxDecoration quickAccordionCard({required bool focused}) => BoxDecoration(
    color: focused ? colors.focusedFill : colors.tile,
    borderRadius: _radii.borderSmall,
    border: Border.all(
      color: focused ? colors.divider : colors.dividerSoft,
      width: rule,
    ),
  );

  /// Vertical icon rail on the left edge of the quick menu.
  BoxDecoration get quickRail => BoxDecoration(
    color: colors.chrome,
    border: Border(
      right: BorderSide(color: colors.divider, width: rule),
    ),
  );

  /// One tab button inside the quick menu's vertical icon rail.
  BoxDecoration quickRailButton({required bool active}) => BoxDecoration(
    color: active ? colors.accentSoft : Colors.transparent,
    borderRadius: _radii.borderSmall,
    border: active ? Border.all(color: colors.accentBorder, width: rule) : null,
  );

  /// Trough of a segmented control.
  BoxDecoration get segmentTrack =>
      BoxDecoration(color: colors.background, borderRadius: _radii.borderPanel);

  /// One segment: filled with the accent when it is the current value.
  BoxDecoration segment({required bool selected}) => BoxDecoration(
    color: selected ? colors.accent : Colors.transparent,
    borderRadius: _radii.borderPanel,
  );

  /// Small accent chip ("Modified").
  BoxDecoration get accentChip => BoxDecoration(
    color: colors.accentSoft,
    borderRadius: _radii.borderPanel,
    border: Border.all(color: colors.accentBorder, width: rule),
  );

  /// Subtle neutral chip ("Global", "Inherited").
  BoxDecoration get mutedChip => BoxDecoration(
    color: colors.dividerSoft,
    borderRadius: _radii.borderPanel,
    border: Border.all(color: colors.divider, width: rule),
  );

  /// Card surface inside the quick menu performance tab.
  BoxDecoration get perfCard => BoxDecoration(
    color: colors.background,
    borderRadius: _radii.borderSmall,
    border: Border.all(color: colors.dividerSoft, width: rule),
  );

  /// Info card grouping the active game profile header and resource usage
  /// inside the quick menu.
  BoxDecoration get quickInfoCard => BoxDecoration(
    color: colors.tile,
    borderRadius: _radii.borderSmall,
    border: Border.all(color: colors.dividerSoft, width: rule),
  );

  /// Darker recessed full-width section visually separating the expanded
  /// Advanced controls from the main quick menu surface.
  BoxDecoration get quickAdvancedGroup => BoxDecoration(
    color: colors.background,
    border: Border(
      top: BorderSide(color: colors.divider, width: rule),
      bottom: BorderSide(color: colors.divider, width: rule),
    ),
  );

  /// Row of a Settings list or sidebar: lit when it holds the focus, or tinted
  /// with the accent when it is the active sidebar item.
  BoxDecoration listRow({required bool focused, bool active = false}) =>
      BoxDecoration(
        color: active
            ? colors.accentSoft
            : focused
            ? colors.focusedFill
            : Colors.transparent,
        borderRadius: _radii.borderRow,
        border: active
            ? Border.all(color: colors.accentBorder, width: rule)
            : null,
      );

  /// Hairline under a Settings row.
  BoxDecoration get rowRule => BoxDecoration(
    border: Border(bottom: BorderSide(color: colors.dividerSoft)),
  );

  // --- Bars -----------------------------------------------------------------

  /// Header of Settings and Controllers: rule underneath.
  BoxDecoration get headerBar => BoxDecoration(
    color: colors.chrome,
    border: Border(bottom: BorderSide(color: colors.divider)),
  );

  /// Footer holding the controller hints: rule above.
  BoxDecoration get footerBar => BoxDecoration(
    color: colors.chrome,
    border: Border(top: BorderSide(color: colors.divider)),
  );

  /// Controller glyph: a disc, or a rounded pill for shoulder buttons and the
  /// D-pad pair, [size] tall.
  BoxDecoration hintGlyph({required double size, required bool wide}) =>
      BoxDecoration(
        color: colors.onSurface,
        borderRadius: BorderRadius.circular(wide ? size * .32 : size / 2),
      );

  // --- Cards ----------------------------------------------------------------

  /// The card that asks for a gesture ("press a button or combo"): accent
  /// outline with a soft glow.
  BoxDecoration get learningCard => BoxDecoration(
    color: colors.tile,
    borderRadius: BorderRadius.circular(4 * unit),
    border: Border.all(color: colors.accent, width: 3 * unit),
    boxShadow: [
      BoxShadow(
        color: colors.accent.withValues(alpha: .18),
        blurRadius: 22 * unit,
      ),
    ],
  );

  // --- Virtual keyboard -----------------------------------------------------

  /// The panel docked to the bottom edge.
  BoxDecoration get keyboardPanel => BoxDecoration(
    color: colors.surface,
    borderRadius: BorderRadius.vertical(top: Radius.circular(_radii.panel)),
    boxShadow: [
      BoxShadow(
        color: colors.shadow.withValues(alpha: .45),
        blurRadius: 40 * unit,
      ),
    ],
  );

  BoxDecoration get textField => BoxDecoration(
    color: colors.background,
    borderRadius: _radii.borderSmall,
    border: Border.all(color: colors.divider, width: rule),
  );

  BoxDecoration keyCap(KeyCapTone tone) => BoxDecoration(
    color: switch (tone) {
      KeyCapTone.character => colors.keyFill,
      KeyCapTone.special => colors.keyFillSpecial,
      KeyCapTone.lit => colors.accent.withValues(alpha: .28),
      KeyCapTone.accent => colors.accent,
    },
    borderRadius: _radii.borderSmall,
    border: tone == KeyCapTone.lit
        ? Border.all(color: colors.accent, width: rule)
        : null,
  );

  // --- Toast ----------------------------------------------------------------

  /// The toast pill, in the colour of its severity.
  BoxDecoration toast({required Color tone, required bool error}) =>
      BoxDecoration(
        color: colors.toastFill,
        borderRadius: BorderRadius.circular(_radii.toast),
        border: Border.all(
          color: tone.withValues(alpha: error ? .85 : .5),
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: colors.shadow.withValues(alpha: .4),
            blurRadius: 16 * unit,
            offset: Offset(0, 4 * unit),
          ),
        ],
      );

  // --- Console design-system surfaces & metrics (aligned to 1080p scale) ----

  EdgeInsets get consoleCardPadding =>
      EdgeInsets.symmetric(horizontal: 18 * unit, vertical: 13 * unit);
  EdgeInsets get consoleTilePadding =>
      EdgeInsets.symmetric(horizontal: 16 * unit, vertical: 9 * unit);
  EdgeInsets get consoleTrackPadding => EdgeInsets.all(4 * unit);
  double get consoleRowGap => 10 * unit;
  double get consoleInlineGap => 10 * unit;
  double get consoleSmallGap => 6 * unit;
  double get consoleSectionGap => 20 * unit;
  double get consoleTileHeight => 80 * unit;
  double get consoleWireGuardHeight => 84 * unit;
  double get consoleSliderTrackHeight => 7 * unit;
  double get consoleSliderThumbSize => 19 * unit;
  double get consoleSliderAreaHeight => 22 * unit;
  double get consoleSegmentHeight => 40 * unit;
  double get consoleToggleWidth => 54 * unit;
  double get consoleToggleHeight => 30 * unit;
  double get consoleToggleKnobSize => 22 * unit;
  double get consoleToggleInset => 4 * unit;
  double get consoleIconSize => 22 * unit;
  double get consoleChevronSize => 22 * unit;
  double get consoleStepperValueMinWidth => 96 * unit;
  double get consoleGlyphSize => 28 * unit;
  double get consoleGlyphWideHeight => 26 * unit;
  double get consoleGlyphWideMinWidth => 36 * unit;
  EdgeInsets get consoleGlyphWidePadding =>
      EdgeInsets.symmetric(horizontal: 8 * unit);

  /// Pure white 2 px controller focus ring with subtle white halo (never uses
  /// the accent colour so focus stays distinct from active states).
  BoxDecoration consoleFocusRing({
    required double radius,
    Color? fill,
    Color? idleBorder,
  }) => BoxDecoration(
    color: fill ?? colors.cardIdle,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: colors.focusOutline, width: 2.0),
    boxShadow: [BoxShadow(color: colors.focusHalo, blurRadius: 10 * unit)],
  );

  /// Standard rounded console card (`cardIdle` at rest, `cardHover` when
  /// focused/hovered, pure white 2 px border + soft white halo when focused).
  BoxDecoration consoleCard({
    required bool focused,
    bool hovered = false,
    BorderRadius? borderRadius,
    Color? fill,
    Color? idleBorder,
  }) {
    final radius = borderRadius ?? _radii.borderMd;
    return BoxDecoration(
      color: fill ?? (focused || hovered ? colors.cardHover : colors.cardIdle),
      borderRadius: radius,
      border: Border.all(
        color: focused
            ? colors.focusOutline
            : (idleBorder ?? Colors.transparent),
        width: focused ? 2.0 : rule,
      ),
      boxShadow: focused
          ? [BoxShadow(color: colors.focusHalo, blurRadius: 10 * unit)]
          : null,
    );
  }

  /// Active console card (`accentSoft` fill + `accentBorder` outline, or pure
  /// white focus ring when focused).
  BoxDecoration consoleCardActive({
    required bool focused,
    BorderRadius? borderRadius,
  }) => consoleCard(
    focused: focused,
    borderRadius: borderRadius,
    fill: colors.accentSoft,
    idleBorder: colors.accentBorder,
  );

  /// Danger console card (`dangerFillSoft` + `dangerBorder`, or pure white
  /// focus ring when focused).
  BoxDecoration consoleCardDanger({
    required bool focused,
    BorderRadius? borderRadius,
  }) => consoleCard(
    focused: focused,
    borderRadius: borderRadius,
    fill: colors.dangerFillSoft,
    idleBorder: colors.dangerBorder,
  );

  /// Dark recessed trough for `ConsoleSegmentedControl`.
  BoxDecoration get consoleSegmentedTrack => BoxDecoration(
    color: colors.segmentedTrack,
    borderRadius: _radii.borderSm,
  );

  /// One pill inside `ConsoleSegmentedControl`: solid `accent` when selected.
  BoxDecoration consoleSegment({required bool selected}) => BoxDecoration(
    color: selected ? colors.accent : Colors.transparent,
    borderRadius: _radii.borderSm,
  );

  /// Track behind a `ConsoleSliderCard` (`5 px` rounded pill).
  BoxDecoration get consoleSliderTrack => BoxDecoration(
    color: colors.sliderTrack,
    borderRadius: _radii.pill(consoleSliderTrackHeight),
  );

  /// Filled accent region of a `ConsoleSliderCard`.
  BoxDecoration get consoleSliderFill => BoxDecoration(
    color: colors.accent,
    borderRadius: _radii.pill(consoleSliderTrackHeight),
  );

  /// Circular white thumb of a `ConsoleSliderCard` (`14 px`).
  BoxDecoration get consoleSliderThumb => BoxDecoration(
    color: colors.focusOutline,
    shape: BoxShape.circle,
    boxShadow: [
      BoxShadow(
        color: colors.shadow.withValues(alpha: .35),
        blurRadius: 4 * unit,
        offset: Offset(0, 1 * unit),
      ),
    ],
  );

  /// Capsule track of `ConsoleToggleRow` (`40×22 px`).
  BoxDecoration consoleToggleTrack({
    required bool on,
    required double height,
  }) => BoxDecoration(
    color: on ? colors.accent : colors.toggleOffTrack,
    borderRadius: _radii.pill(height),
  );

  /// Circular knob of `ConsoleToggleRow`.
  BoxDecoration consoleToggleKnob({required bool on}) => BoxDecoration(
    color: on ? colors.focusOutline : colors.toggleOffKnob,
    shape: BoxShape.circle,
    boxShadow: [
      BoxShadow(
        color: colors.shadow.withValues(alpha: .28),
        blurRadius: 3 * unit,
        offset: Offset(0, 1 * unit),
      ),
    ],
  );

  /// Subtle pill/circle glyph for controller button hints (`ConsoleGlyph`).
  BoxDecoration consoleGlyph({required double height, required bool wide}) =>
      BoxDecoration(
        color: colors.glyphFill,
        borderRadius: _radii.pill(height),
        border: Border.all(color: colors.glyphBorder, width: rule),
      );

  /// Neutral dark gradient fallback for covers without artwork.
  BoxDecoration get consoleCoverFallback => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [colors.coverFallbackTop, colors.coverFallbackBottom],
    ),
    border: Border.all(color: colors.borderSubtle, width: rule),
  );
}
