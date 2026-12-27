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

/// Controller focus of a card, drawn on its edge: a light line, then a ring of
/// the accent outside it only. A box shadow would also show through the
/// translucent fill. Takes the room of the resting border, so nothing moves
/// when the focus arrives.
class ConsoleFocusBorder extends Border {
  const ConsoleFocusBorder({
    required BorderSide line,
    required this.halo,
    required this.haloWidth,
    required this.inset,
  }) : super.fromBorderSide(line);

  final Color halo;
  final double haloWidth;
  final double inset;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(inset);

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    TextDirection? textDirection,
    BoxShape shape = BoxShape.rectangle,
    BorderRadius? borderRadius,
  }) {
    final edge = (borderRadius ?? BorderRadius.zero).toRRect(rect);
    canvas
      ..drawDRRect(edge.inflate(haloWidth), edge, Paint()..color = halo)
      ..drawRRect(
        edge,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = top.width
          ..color = top.color,
      );
  }

  @override
  bool operator ==(Object other) =>
      other is ConsoleFocusBorder &&
      other.top == top &&
      other.halo == halo &&
      other.haloWidth == haloWidth &&
      other.inset == inset;

  @override
  int get hashCode => Object.hash(top, halo, haloWidth, inset);
}

@immutable
class LauncherSurfaces {
  const LauncherSurfaces(this.unit, this.colors, this._radii);

  final double unit;
  final LauncherColors colors;
  final LauncherRadii _radii;

  /// Thickness of the rules between header, list and footer: one physical
  /// pixel at the reference, at most two when scaled up.
  double get rule => unit.clamp(1.0, 2.0);

  // --- Panels ---------------------------------------------------------------

  /// Shadow under a modal panel.
  List<BoxShadow> get panelShadow => [
    BoxShadow(
      color: colors.shadow.withValues(alpha: .65),
      blurRadius: 64 * _px,
      offset: Offset(0, 24 * _px),
    ),
  ];

  /// Modal panel: Guide, Power, Options, quick menu.
  BoxDecoration get panel => BoxDecoration(
    color: colors.surface,
    borderRadius: _radii.borderXl,
    boxShadow: panelShadow,
  );

  /// Subtle hairline border framing dark surfaces, covers and panels.
  BoxDecoration surfaceOutline(BorderRadius borderRadius, {double? width}) =>
      BoxDecoration(
        borderRadius: borderRadius,
        border: Border.all(
          color: colors.onSurface.withValues(alpha: .12),
          width: width ?? _px.clamp(1.0, 3.0),
        ),
      );

  /// Line around [panel], over its header and footer.
  BoxDecoration get panelOutline => surfaceOutline(_radii.borderXl);

  /// Read-only box of a dialog (technical details), and the block a command is
  /// printed on.
  BoxDecoration get detailBox => BoxDecoration(
    color: colors.onSurface.withValues(alpha: .035),
    borderRadius: _radii.borderMd,
  );
  BoxDecoration get codeBlock => BoxDecoration(
    color: colors.shadow.withValues(alpha: .35),
    borderRadius: BorderRadius.circular(4 * _px),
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

  /// Active graphics pipeline bar at the top of the Graphics tab.
  BoxDecoration get quickPipelineBar => BoxDecoration(
    color: colors.background,
    borderRadius: _radii.borderSmall,
    border: Border.all(color: colors.dividerSoft, width: rule),
  );

  /// Recessed card of the quick menu: graphics chain, live telemetry.
  BoxDecoration get quickRecessedCard => BoxDecoration(
    color: colors.chrome,
    borderRadius: _radii.borderMd,
    border: Border.all(color: colors.divider, width: rule),
  );

  /// The quick menu drawer, against the right edge.
  BoxDecoration get quickDrawer => sidePanel.copyWith(
    border: Border(
      left: BorderSide(color: colors.borderHairline, width: rule),
    ),
  );

  /// Closes the status strip of the quick menu, inside its height.
  BoxDecoration get quickStrip => BoxDecoration(
    border: Border(
      bottom: BorderSide(color: colors.dividerSoft, width: rule),
    ),
  );
  BoxDecoration get quickFooter => BoxDecoration(
    color: colors.chrome,
    border: Border(
      top: BorderSide(color: colors.divider, width: rule),
    ),
  );

  /// Header of an open graphics engine: its card is drawn behind it.
  BoxDecoration quickAccordionHeader({required bool focused}) =>
      consoleCard(focused: focused, fill: Colors.transparent);
  BoxDecoration get quickAccordionBody => BoxDecoration(
    color: colors.shadow.withValues(alpha: .2),
    border: Border(
      top: BorderSide(color: colors.dividerSoft, width: rule),
    ),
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
    borderRadius: _radii.borderMd,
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

  // --- Console surfaces & metrics (pixels of the 720p mock-ups) -------------

  double get _px => mockupPixel * unit;

  EdgeInsets get consoleCardPadding =>
      EdgeInsets.symmetric(horizontal: 12 * _px, vertical: 10 * _px);
  EdgeInsets get consoleTilePadding => consoleCardPadding;
  EdgeInsets get consoleTrackPadding => EdgeInsets.all(4 * _px);
  EdgeInsets get pillPadding =>
      EdgeInsets.symmetric(horizontal: 10 * _px, vertical: 4 * _px);
  EdgeInsets get primaryButtonPadding =>
      EdgeInsets.symmetric(horizontal: 12 * _px, vertical: 6 * _px);

  /// Between the label line of a card and its control, and between two rows.
  double get consoleRowGap => 8 * _px;
  double get consoleInlineGap => 8 * _px;
  double get consoleIconGap => 10 * _px;
  double get consoleSmallGap => 4 * _px;
  double get consoleSectionGap => 16 * _px;
  double get consoleTileLabelGap => 6 * _px;
  double get consoleSliderTrackHeight => 6 * _px;
  double get consoleSliderThumbSize => 16 * _px;
  double get consoleSliderAreaHeight => 16 * _px;
  double get consoleSegmentHeight => 28.5 * _px;
  double get consoleToggleWidth => 36 * _px;
  double get consoleToggleHeight => 20 * _px;
  double get consoleToggleKnobSize => 16 * _px;
  double get consoleToggleInset => 2 * _px;
  double get consoleIconSize => 16 * _px;

  /// Icon of a section summary, at the end of its heading.
  double get consoleSummaryIconSize => 12 * _px;

  /// Chevron of a row, and the square it is pressed in.
  double get consoleChevronSize => 16 * _px;
  double get consoleChevronBox => 28 * _px;
  double get consoleChevronSmallSize => 14 * _px;
  double get consoleChevronSmallBox => 24 * _px;
  double get consoleStepperValueMinWidth => 74 * _px;
  double get consoleStepperGap => 6 * _px;
  double get consoleTunnelMinWidth => 58 * _px;
  double get consoleGlyphSize => 18 * _px;
  double get consoleGlyphWideHeight => 18 * _px;
  double get consoleGlyphWideMinWidth => 18 * _px;
  EdgeInsets get consoleGlyphWidePadding =>
      EdgeInsets.symmetric(horizontal: 6 * _px);

  /// Widest the value at the end of an action row grows.
  double get consoleTrailingMaxWidth => 260 * _px;

  /// Opacity of a control the system cannot drive.
  double get consoleDisabledOpacity => .45;

  double get consoleFocusWidth => (2 * _px).clamp(2.0, 5.0);

  /// Focus ring: a crisp light line on the edge, then a ring of the accent.
  ConsoleFocusBorder get consoleFocusBorder => ConsoleFocusBorder(
    line: BorderSide(color: colors.focusOutline, width: consoleFocusWidth),
    halo: colors.accentHalo,
    haloWidth: 3 * _px,
    inset: rule,
  );

  /// Standard rounded console card: the focus only adds its ring, the fill
  /// stays the one at rest.
  BoxDecoration consoleCard({
    required bool focused,
    bool hovered = false,
    BorderRadius? borderRadius,
    Color? fill,
    Color? idleBorder,
  }) {
    final radius = borderRadius ?? _radii.borderMd;
    return BoxDecoration(
      color: fill ?? (hovered ? colors.cardHover : colors.cardIdle),
      borderRadius: radius,
      border: focused
          ? consoleFocusBorder
          : Border.all(color: idleBorder ?? Colors.transparent, width: rule),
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

  /// One core of the processor's live histogram, flat at the bottom.
  BoxDecoration get perfCoreBar => BoxDecoration(
    color: colors.accent,
    borderRadius: BorderRadius.vertical(
      top: Radius.circular(2 * mockupPixel * unit),
    ),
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
    border: Border.all(color: colors.sliderThumbBorder, width: 2 * _px),
    boxShadow: [
      BoxShadow(
        color: colors.shadow.withValues(alpha: .5),
        blurRadius: 6 * _px,
        offset: Offset(0, 2 * _px),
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
      BoxDecoration(color: colors.glyphFill, borderRadius: _radii.pill(height));

  /// Accent square behind the icon of a page heading.
  BoxDecoration get consoleHeadingBadge =>
      BoxDecoration(color: colors.accentSoft, borderRadius: _radii.borderMd);

  /// Card of the controllers page; [active]: a connected Bluetooth device.
  BoxDecoration controllerCard({required bool focused, bool active = false}) =>
      consoleCard(
        focused: focused,
        borderRadius: _radii.borderLg,
        fill: active ? colors.accentSoft : colors.surface,
        idleBorder: active ? colors.accentBorder : colors.divider,
      );

  /// Its search button, filled with the accent while it searches, and the ring
  /// drawn over it.
  BoxDecoration controllerSearch({required bool scanning}) => BoxDecoration(
    color: scanning
        ? colors.accent
        : colors.focusOutline.withValues(alpha: .06),
    borderRadius: _radii.borderMd,
  );
  BoxDecoration controllerSearchRing({required bool focused}) =>
      consoleCard(focused: focused, fill: Colors.transparent);

  /// Box around the details of a switch, under it.
  EdgeInsets get consoleDetailsPadding => EdgeInsets.all(12 * _px);
  BoxDecoration get consoleDetails => BoxDecoration(
    color: colors.focusOutline.withValues(alpha: .02),
    borderRadius: _radii.borderLg,
    border: Border.all(
      color: colors.focusOutline.withValues(alpha: .07),
      width: rule,
    ),
  );

  /// Large card of a page (profile, activity): hairline and wide corners.
  BoxDecoration consoleGroupCard({required bool focused}) => consoleCard(
    focused: focused,
    borderRadius: _radii.borderLg,
    fill: colors.cardIdle,
    idleBorder: colors.divider,
  );

  /// One line of [consoleGroupCard]: only its focus shows, following the
  /// corners of the card at both ends.
  BoxDecoration consoleGroupRow({
    required bool focused,
    required bool first,
    required bool last,
  }) => BoxDecoration(
    borderRadius: BorderRadius.vertical(
      top: first ? _radii.borderLg.topLeft : Radius.zero,
      bottom: last ? _radii.borderLg.bottomLeft : Radius.zero,
    ),
    border: focused ? consoleFocusBorder : null,
  );

  /// Trough of the filters over a list.
  BoxDecoration get consoleFilterTrack => BoxDecoration(
    color: colors.cardIdle,
    borderRadius: _radii.borderMd,
    border: Border.all(color: colors.divider, width: rule),
  );

  /// The one accented button of a page.
  BoxDecoration consolePrimaryButton({required bool focused}) => consoleCard(
    focused: focused,
    fill: colors.accent,
    borderRadius: _radii.borderMd,
  );

  /// Disc of a player without a picture nor a chosen colour, in Settings.
  BoxDecoration get profileDisc => BoxDecoration(
    shape: BoxShape.circle,
    color: colors.accentSoft,
    border: Border.all(color: colors.accentBorder, width: rule),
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

  /// Square badge holding an icon on the neutral cover gradient.
  BoxDecoration consoleIconBadge({BorderRadius? borderRadius}) => BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [colors.coverFallbackTop, colors.coverFallbackBottom],
    ),
    borderRadius: borderRadius ?? _radii.borderSm,
    border: Border.all(color: colors.borderSubtle, width: rule),
  );
}
